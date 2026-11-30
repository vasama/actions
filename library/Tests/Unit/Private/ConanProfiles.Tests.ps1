BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force

	# Reads a value from profile lines: Get-ProfileValue $Lines 'compiler.version'
	function Get-ProfileValue([string[]]$Lines, [string]$Key)
	{
		$Line = $Lines | Where-Object { $_.StartsWith("$Key=") } | Select-Object -First 1
		return $Line ? $Line.Substring($Key.Length + 1) : $null
	}

	# Mock needs an existing command to replace, and the unit test runners do not install Conan.
	function global:conan { }
}

AfterAll {
	Remove-Item function:conan
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'ConvertTo-ConanProfile' {
	It 'writes includes then sections in order' {
		InModuleScope Vasama.Actions {
			ConvertTo-ConanProfile -Include 'a', 'b' -Sections ([ordered]@{
				settings = [ordered]@{ os = 'Linux'; arch = 'x86_64' }
				platform_tool_requires = @('cmake/4.0.0')
			})
		} | Should -Be @(
			'include(a)'
			'include(b)'
			'[settings]'
			'os=Linux'
			'arch=x86_64'
			'[platform_tool_requires]'
			'cmake/4.0.0'
		)
	}
}

Describe 'Get-CompilerMajorVersion' {
	It 'parses <Output> from <Executable>' -ForEach @(
		@{ Executable = 'g++'; Output = '15' }
		@{ Executable = 'clang++'; Output = '22.1.8' }
	) {
		InModuleScope Vasama.Actions -Parameters $_ {
			Mock $Executable { $Output } -ParameterFilter { $args[0] -eq '-dumpversion' }
			Get-CompilerMajorVersion $Executable
		} | Should -Be ($Output -split '\.')[0]
	}

	It 'parses clang-cl --version' {
		# Mock needs an existing command to replace.
		function global:clang-cl.exe { }

		InModuleScope Vasama.Actions {
			Mock clang-cl.exe { 'clang version 19.1.5'; 'Target: x86_64-pc-windows-msvc' }
			Get-CompilerMajorVersion 'clang-cl.exe'
		} | Should -Be '19'

		Remove-Item function:clang-cl.exe
	}

	It 'rejects unparseable output' {
		{
			InModuleScope Vasama.Actions {
				Mock g++ { 'nonsense' }
				Get-CompilerMajorVersion 'g++'
			}
		} | Should -Throw 'Unable to detect the version*'
	}
}

Describe 'Find-UnixCompiler' {
	BeforeAll {
		# Fakes the given commands on the PATH. Each has a version and an optional --version banner.
		function Set-FakeCompilers([hashtable]$Commands)
		{
			$script:FakeCompilers = $Commands

			Mock Get-Command -ModuleName Vasama.Actions {
				foreach ($Pattern in $Name)
				{
					$script:FakeCompilers.Keys | Where-Object { $_ -like $Pattern } |
						ForEach-Object { [PSCustomObject]@{ Name = $_; Source = "/usr/bin/$_" } }
				}
			}

			Mock Get-CompilerMajorVersion -ModuleName Vasama.Actions { $script:FakeCompilers[$Executable].Version }
			Mock Get-CompilerBanner -ModuleName Vasama.Actions { $script:FakeCompilers[$Executable].Banner ?? $Executable }
		}
	}

	It 'picks the newest version' {
		Set-FakeCompilers @{
			'gcc' = @{ Version = 13 }; 'g++' = @{ Version = 13 }
			'gcc-15' = @{ Version = 15 }; 'g++-15' = @{ Version = 15 }
			'gcc-14' = @{ Version = 14 }; 'g++-14' = @{ Version = 14 }
		}

		$Found = InModuleScope Vasama.Actions { Find-UnixCompiler gcc }

		$Found.C | Should -Be 'gcc-15'
		$Found.Cxx | Should -Be 'g++-15'
		$Found.Version | Should -Be 15
	}

	It 'prefers the unversioned name on a tie' {
		Set-FakeCompilers @{
			'clang' = @{ Version = 22; Banner = 'clang version 22' }; 'clang++' = @{ Version = 22; Banner = 'clang version 22' }
			'clang-22' = @{ Version = 22; Banner = 'clang version 22' }; 'clang++-22' = @{ Version = 22; Banner = 'clang version 22' }
		}

		(InModuleScope Vasama.Actions { Find-UnixCompiler clang }).Cxx | Should -Be 'clang++'
	}

	It 'skips a C++ compiler without a matching C compiler' {
		Set-FakeCompilers @{
			'gcc-14' = @{ Version = 14 }; 'g++-14' = @{ Version = 14 }
			'g++-15' = @{ Version = 15 }
		}

		(InModuleScope Vasama.Actions { Find-UnixCompiler gcc }).Cxx | Should -Be 'g++-14'
	}

	It 'ignores other commands that match the wildcard' {
		Set-FakeCompilers @{
			'clang' = @{ Version = 22; Banner = 'clang version 22' }; 'clang++' = @{ Version = 22; Banner = 'clang version 22' }
			'clang-format' = @{ Version = 99 }; 'clang++-wrapper' = @{ Version = 99 }
		}

		(InModuleScope Vasama.Actions { Find-UnixCompiler clang }).Version | Should -Be 22
	}

	It 'does not take Apple Clang for gcc' {
		Set-FakeCompilers @{
			'gcc' = @{ Version = 17; Banner = 'Apple clang version 17.0.0' }
			'g++' = @{ Version = 17; Banner = 'Apple clang version 17.0.0' }
		}

		InModuleScope Vasama.Actions { Find-UnixCompiler gcc } | Should -BeNullOrEmpty
	}

	It 'detects Apple Clang' {
		Set-FakeCompilers @{
			'clang' = @{ Version = 17; Banner = 'Apple clang version 17.0.0' }
			'clang++' = @{ Version = 17; Banner = 'Apple clang version 17.0.0' }
		}

		(InModuleScope Vasama.Actions { Find-UnixCompiler clang }).Apple | Should -BeTrue
	}

	It 'returns nothing when no compiler is found' {
		Set-FakeCompilers @{}

		InModuleScope Vasama.Actions { Find-UnixCompiler gcc } | Should -BeNullOrEmpty
	}
}

Describe 'Get-UnixConanCompilerProfiles' {
	BeforeEach {
		Mock Find-UnixCompiler -ModuleName Vasama.Actions {
			switch ($Compiler)
			{
				'gcc' { [PSCustomObject]@{ C = 'gcc-15'; Cxx = 'g++-15'; Version = 15; Apple = $false } }
				'clang' { [PSCustomObject]@{ C = 'clang'; Cxx = 'clang++'; Version = 17; Apple = $Apple } }
			}
		}
	}

	It 'generates a profile per compiler on Linux' {
		$Apple = $false
		$Profiles = InModuleScope Vasama.Actions { Get-UnixConanCompilerProfiles x86_64 Linux }

		$Profiles.Keys | Should -Be @('gcc', 'clang')
		$Profiles['gcc'][0] | Should -Be 'include(vsm-host)'
		Get-ProfileValue $Profiles['gcc'] 'compiler' | Should -Be 'gcc'
		Get-ProfileValue $Profiles['gcc'] 'compiler.version' | Should -Be '15'
		Get-ProfileValue $Profiles['gcc'] 'compiler.libcxx' | Should -Be 'libstdc++11'
		Get-ProfileValue $Profiles['gcc'] 'os' | Should -Be 'Linux'
		Get-ProfileValue $Profiles['gcc'] 'tools.build:compiler_executables' | Should -Be '{"c":"gcc-15","cpp":"g++-15"}'
	}

	It 'uses apple-clang and libc++ on macOS' {
		$Apple = $true
		$Profiles = InModuleScope Vasama.Actions { Get-UnixConanCompilerProfiles x86_64 Macos }

		Get-ProfileValue $Profiles['clang'] 'compiler' | Should -Be 'apple-clang'
		Get-ProfileValue $Profiles['clang'] 'compiler.libcxx' | Should -Be 'libc++'
		Get-ProfileValue $Profiles['clang'] 'os' | Should -Be 'Macos'
	}

	It 'skips compilers that are not found' {
		Mock Find-UnixCompiler -ModuleName Vasama.Actions { } -ParameterFilter { $Compiler -eq 'gcc' }

		(InModuleScope Vasama.Actions { Get-UnixConanCompilerProfiles x86_64 Linux }).Keys | Should -Be @('clang')
	}
}

Describe 'Get-MsvcToolsetVersion' {
	It 'maps toolset <Toolset> to <CompilerVersion>/<RuntimeVersion>' -ForEach @(
		@{ Toolset = '14.38.33130'; CompilerVersion = '193'; RuntimeVersion = 'v143' }
		@{ Toolset = '14.44.35207'; CompilerVersion = '194'; RuntimeVersion = 'v144' }
		@{ Toolset = '14.50.35717'; CompilerVersion = '195'; RuntimeVersion = 'v145' }
	) {
		$File = New-Item -Force -Path "$TestDrive/vs/VC/Auxiliary/Build/Microsoft.VCToolsVersion.default.txt" -Value "$Toolset`r`n"

		$Version = InModuleScope Vasama.Actions -Parameters @{ VsPath = "$TestDrive/vs" } { Get-MsvcToolsetVersion $VsPath }

		$Version.CompilerVersion | Should -Be $CompilerVersion
		$Version.RuntimeVersion | Should -Be $RuntimeVersion
	}
}

Describe 'Get-WindowsConanCompilerProfiles' {
	BeforeEach {
		# TestDrive is shared by the tests in a block.
		$VsPath = (New-Item -ItemType Directory -Path "$TestDrive/vs-$(New-Guid)").FullName

		Mock Get-VisualStudioInstance -ModuleName Vasama.Actions {
			[PSCustomObject]@{
				installationPath = $VsPath
				installationVersion = '18.0.11205.157'
				displayName = 'Visual Studio Enterprise 2026'
				# As vswhere reports it for Visual Studio 2026; up to 2022 it was the year:
				catalog = [PSCustomObject]@{ productLineVersion = '18' }
			}
		}
		Mock Get-MsvcToolsetVersion -ModuleName Vasama.Actions {
			[PSCustomObject]@{ Toolset = '14.50.35717'; CompilerVersion = '195'; RuntimeVersion = 'v145' }
		}
		Mock Get-CompilerMajorVersion -ModuleName Vasama.Actions { '20' } -ParameterFilter { $Executable -like '*clang-cl.exe' }
		Mock Get-CompilerMajorVersion -ModuleName Vasama.Actions { '22' } -ParameterFilter { $Executable -like '*clang++*' }
		Mock Get-Command -ModuleName Vasama.Actions { } -ParameterFilter { $Name -eq 'clang++' }

		$env:SavedLLVMInstallDir = $env:LLVMInstallDir
		$env:LLVMInstallDir = $null
	}

	AfterEach {
		$env:LLVMInstallDir = $env:SavedLLVMInstallDir
		$env:SavedLLVMInstallDir = $null
	}

	It 'throws when the display name has no product year' {
		Mock Get-VisualStudioInstance -ModuleName Vasama.Actions {
			[PSCustomObject]@{
				installationPath = $VsPath
				installationVersion = '18.0.11205.157'
				displayName = 'Visual Studio Enterprise'
				catalog = [PSCustomObject]@{ productLineVersion = '18' }
			}
		}

		{ InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 } } |
			Should -Throw "Unable to determine the product year of 'Visual Studio Enterprise'"
	}

	It 'generates nothing without Visual Studio' {
		Mock Get-VisualStudioInstance -ModuleName Vasama.Actions { }

		(InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 }).Count | Should -Be 0
	}

	It 'generates msvc from the Visual Studio installation' {
		$Profile = (InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 })['msvc']

		Get-ProfileValue $Profile 'compiler' | Should -Be 'msvc'
		Get-ProfileValue $Profile 'compiler.version' | Should -Be '195'
		Get-ProfileValue $Profile 'compiler.runtime' | Should -Be 'dynamic'
		Get-ProfileValue $Profile 'os' | Should -Be 'Windows'
		Get-ProfileValue $Profile 'tools.cmake.cmaketoolchain:generator' | Should -Be 'Visual Studio 18 2026'
		Get-ProfileValue $Profile 'tools.microsoft.msbuild:vs_version' | Should -Be '18'
	}

	It 'generates clang-cl from the LLVM bundled with Visual Studio' {
		New-Item -Force -Path "$VsPath/VC/Tools/Llvm/x64/bin/clang-cl.exe" | Out-Null

		$Profile = (InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 })['clang-cl']

		Get-ProfileValue $Profile 'compiler' | Should -Be 'clang'
		Get-ProfileValue $Profile 'compiler.version' | Should -Be '20'
		Get-ProfileValue $Profile 'compiler.runtime_version' | Should -Be 'v145'
		Get-ProfileValue $Profile 'tools.build:exelinkflags+' | Should -Be '["clang_rt.builtins-x86_64.lib"]'
		Get-ProfileValue $Profile 'tools.cmake.cmaketoolchain:generator' | Should -Be 'Visual Studio 18 2026'
	}

	It 'generates clang-cl from LLVMInstallDir' {
		New-Item -Force -Path "$TestDrive/llvm/bin/clang-cl.exe" | Out-Null
		$env:LLVMInstallDir = "$TestDrive/llvm"

		(InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 }).Keys | Should -Contain 'clang-cl'
		Should -Invoke Get-CompilerMajorVersion -ModuleName Vasama.Actions -ParameterFilter {
			$Executable -like "$TestDrive*llvm*clang-cl.exe"
		}
	}

	It 'skips clang-cl when it is not installed' {
		(InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 }).Keys | Should -Not -Contain 'clang-cl'
	}

	It 'generates clang from clang++ on the PATH' {
		Mock Get-Command -ModuleName Vasama.Actions {
			[PSCustomObject]@{ Name = 'clang++.exe'; Source = 'C:/LLVM/bin/clang++.exe' }
		} -ParameterFilter { $Name -eq 'clang++' }

		$Profile = (InModuleScope Vasama.Actions { Get-WindowsConanCompilerProfiles x86_64 })['clang']

		Get-ProfileValue $Profile 'compiler.version' | Should -Be '22'
		Get-ProfileValue $Profile 'compiler.runtime_version' | Should -Be 'v145'
		Get-ProfileValue $Profile 'tools.build:compiler_executables' | Should -Be '{"c":"clang","cpp":"clang++"}'
		Get-ProfileValue $Profile 'tools.build:exelinkflags+' | Should -Be '["-lclang_rt.builtins-x86_64"]'
		Get-ProfileValue $Profile 'tools.cmake.cmaketoolchain:generator' | Should -Be 'Ninja'
	}
}

Describe 'Install-ConanConfig' {
	BeforeEach {
		# TestDrive is shared by the tests in a block.
		$ConanHome = (New-Item -ItemType Directory -Path "$TestDrive/conan-$(New-Guid)").FullName

		Mock cmake -ModuleName Vasama.Actions { 'cmake version 4.2.3' }
		Mock conan -ModuleName Vasama.Actions { } -ParameterFilter { $args[0] -eq 'config' -and $args[1] -eq 'install' }
		Mock conan -ModuleName Vasama.Actions { $ConanHome } -ParameterFilter { $args[0] -eq 'config' -and $args[1] -eq 'home' }
		Mock Get-ConanCompilerProfiles -ModuleName Vasama.Actions {
			[ordered]@{ gcc = @('include(vsm-host)', '[settings]', 'compiler=gcc') }
		}
		Mock Get-PlatformDefaultCompiler -ModuleName Vasama.Actions { 'gcc' }
	}

	It 'writes vsm-host with the CMake version' {
		Install-ConanConfig | Out-Null

		Get-Content "$ConanHome/profiles/vsm-host" | Should -Be @('[platform_tool_requires]', 'cmake/4.2.3')
	}

	It 'writes the compiler profiles' {
		Install-ConanConfig | Should -Be @('vsm-host', 'vsm-gcc')

		Get-Content "$ConanHome/profiles/vsm-gcc" | Should -Contain 'compiler=gcc'
	}

	It 'installs the module configuration' {
		Install-ConanConfig | Out-Null

		Should -Invoke conan -ModuleName Vasama.Actions -Times 1 -Exactly -ParameterFilter {
			$args[0] -eq 'config' -and $args[1] -eq 'install' -and $args[2] -like '*Data*Conan*Config'
		}
	}

	It 'writes no default profile unless asked' {
		Install-ConanConfig | Out-Null

		"$ConanHome/profiles/default" | Should -Not -Exist
	}

	It 'writes the default profile for the platform compiler' {
		Install-ConanConfig -DefaultProfile | Should -Contain 'default'

		$Default = Get-Content "$ConanHome/profiles/default"
		$Default[0] | Should -Be 'include(vsm-gcc)'
		$Default | Should -Contain 'build_type=Debug'
	}

	It 'fails before writing anything when the default compiler is missing' {
		Mock Get-PlatformDefaultCompiler -ModuleName Vasama.Actions { 'msvc' }

		{ Install-ConanConfig -DefaultProfile } | Should -Throw '*msvc was not found'
		"$ConanHome/profiles" | Should -Not -Exist
	}

	It 'fails without CMake' {
		Mock cmake -ModuleName Vasama.Actions { 'something else' }

		{ Install-ConanConfig } | Should -Throw 'Unable to detect CMake version'
	}

	It 'warns when no compiler is found' {
		Mock Get-ConanCompilerProfiles -ModuleName Vasama.Actions { [ordered]@{} }

		Install-ConanConfig -WarningVariable Warnings -WarningAction SilentlyContinue | Out-Null
		$Warnings | Should -Match 'No supported compilers'
	}
}
