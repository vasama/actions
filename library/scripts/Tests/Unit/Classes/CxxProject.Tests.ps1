BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force

	$ProfileRoot = (Resolve-Path "$ModuleRoot/Data/Conan/Profiles").Path

	# Mock needs an existing command to replace, and the unit test runners do not install Conan.
	function global:conan { }

	# `conan profile show --format=json` output for the host profile.
	function New-ConanProfileJson([string[]]$BuildFolderVars, [string]$BuildType = 'Debug')
	{
		ConvertTo-Json -Depth 5 @{
			host = @{
				settings = @{ build_type = $BuildType; compiler = 'gcc'; arch = 'x86_64' }
				conf = @{ 'tools.cmake.cmake_layout:build_folder_vars' = $BuildFolderVars }
			}
		}
	}

	function New-TestProject
	{
		param
		(
			[string]$BuildSystem = 'ninja',
			[string]$Compiler = 'gcc',
			[string]$Configuration = 'Debug',
			[string[]]$Sanitizers = @(),
			[string[]]$ConanProfiles = @()
		)

		New-CxxProject `
			-ProjectPath $ProjectPath `
			-BuildSystem $BuildSystem `
			-Compiler $Compiler `
			-Configuration $Configuration `
			-Sanitizers $Sanitizers `
			-ConanProfiles $ConanProfiles
	}
}

AfterAll {
	Remove-Item function:conan
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

# The constructor maps the OS architecture and rejects anything else.
Describe 'CxxProject' -Skip:([Runtime.InteropServices.RuntimeInformation]::OSArchitecture -notin 'X64', 'X86') {
	BeforeAll {
		$ProjectPath = (New-Item -ItemType Directory -Path "$TestDrive/project" -Force).FullName
	}

	BeforeEach {
		$ProfileJson = New-ConanProfileJson 'settings.compiler', 'settings.build_type'
		Mock conan -ModuleName Vasama.Actions { $ProfileJson } -ParameterFilter { $args[0] -eq 'profile' }
	}

	Context 'argument validation' {
		It 'rejects a missing project directory' {
			{ New-CxxProject -ProjectPath "$TestDrive/missing" -BuildSystem ninja -Compiler gcc } |
				Should -Throw 'The specified project directory does not exist'
		}

		It 'rejects build system <_>' -ForEach @('make', 'xcode') {
			{ New-TestProject -BuildSystem $_ } | Should -Throw "Unsupported build system: '$_'"
		}

		It 'rejects compiler <_>' -ForEach @('icc', 'nvcc') {
			{ New-TestProject -Compiler $_ } | Should -Throw "Unsupported compiler: '$_'"
		}

		It 'rejects clang with visual-studio' {
			{ New-TestProject -BuildSystem visual-studio -Compiler clang } |
				Should -Throw 'Visual Studio does not support Clang*'
		}

		It 'rejects sanitizer <_>' -ForEach @('tsan', 'msan') {
			{ New-TestProject -Sanitizers $_ } | Should -Throw "Unsupported sanitizer: '$_'"
		}

		It 'rejects a sanitizer that has no profile for the compiler' {
			{ New-TestProject -Compiler clang-cl -Sanitizers ubsan } |
				Should -Throw 'ubsan is not supported with clang-cl'
		}

		It 'does not call conan for invalid arguments' {
			{ New-TestProject -Compiler icc } | Should -Throw
			Should -Invoke conan -ModuleName Vasama.Actions -Times 0 -Exactly
		}
	}

	Context 'Conan options' {
		It 'starts with the build type and the base profiles' {
			$Project = New-TestProject -Configuration Release

			$Project._ConanOptions[0..2] | Should -Be @('-s=build_type=Release', '-pr=vsm-host', '-pr=vsm-gcc')
		}

		It 'adds the bundled profiles that exist, in order' {
			$Project = New-TestProject

			$Project._ConanOptions[3..$Project._ConanOptions.Count] | Should -Be @(
				"-pr=$(Join-Path $ProfileRoot tags-prologue)"
				"-pr=$(Join-Path $ProfileRoot ninja)"
				"-pr=$(Join-Path $ProfileRoot tags-compiler)"
				"-pr=$(Join-Path $ProfileRoot gcc-x86_64)"
				"-pr=$(Join-Path $ProfileRoot tags-epilogue)"
			)
		}

		It 'adds sanitizer profiles' {
			$Project = New-TestProject -Sanitizers asan

			$Project._ConanOptions | Should -Contain "-pr=$(Join-Path $ProfileRoot asan)"
			$Project._ConanOptions | Should -Contain "-pr=$(Join-Path $ProfileRoot gcc-asan)"
		}

		It 'adds user profiles before the epilogue' {
			$Project = New-TestProject -ConanProfiles 'my-profile'

			$Project._ConanOptions[-2..-1] | Should -Be @('-pr=my-profile', "-pr=$(Join-Path $ProfileRoot tags-epilogue)")
		}

		It 'passes the options to conan profile show' {
			$Project = New-TestProject

			Should -Invoke conan -ModuleName Vasama.Actions -Times 1 -Exactly -ParameterFilter {
				$args[0] -eq 'profile' -and $args -contains '-s=build_type=Debug' -and $args -contains '-pr=vsm-gcc'
			}
		}
	}

	Context 'CMake preset and build directory' {
		It 'derives the preset from the build folder variables' {
			$Project = New-TestProject

			$Project._ConanPreset | Should -Be 'gcc-debug'
			$Project._CMakePreset | Should -Be 'conan-gcc-debug'
			$Project._BuildDirectory | Should -Be ([IO.Path]::Join($ProjectPath, 'build', 'gcc-debug'))
		}

		It 'supports const. tags' {
			$ProfileJson = New-ConanProfileJson 'const.custom', 'settings.build_type'

			(New-TestProject)._ConanPreset | Should -Be 'custom-debug'
		}

		It 'appends the build type to the directory when it is not a tag' {
			$ProfileJson = New-ConanProfileJson 'settings.compiler' -BuildType Release

			$Project = New-TestProject -Configuration Release

			$Project._ConanPreset | Should -Be 'gcc'
			$Project._BuildDirectory | Should -Be ([IO.Path]::Join($ProjectPath, 'build', 'gcc', 'Release'))
		}

		It 'rejects an unsupported tag' {
			$ProfileJson = New-ConanProfileJson 'options.shared'

			{ New-TestProject } | Should -Throw "Unsupported Conan tag: 'options.shared'"
		}
	}

	Context 'ConanPackageId' {
		BeforeAll {
			# `conan graph info --format json` output: nodes and root are siblings under graph.
			function New-ConanGraphJson([hashtable]$Root, [hashtable]$Nodes)
			{
				ConvertTo-Json -Depth 5 @{ graph = @{ root = $Root; nodes = $Nodes } }
			}
		}

		It 'returns the package id of the consumer node' {
			$GraphJson = New-ConanGraphJson @{ '0' = 'conanfile.py' } @{
				'0' = @{ recipe = 'Consumer'; package_id = 'abc123' }
				'1' = @{ recipe = 'Cache'; package_id = 'def456' }
			}
			Mock conan -ModuleName Vasama.Actions { $GraphJson } -ParameterFilter { $args[0] -eq 'graph' }

			(New-TestProject).ConanPackageId() | Should -Be 'abc123'
		}

		It 'rejects a graph with more than one root' {
			$GraphJson = New-ConanGraphJson @{ '0' = 'a'; '1' = 'b' } @{
				'0' = @{ recipe = 'Consumer'; package_id = 'abc123' }
			}
			Mock conan -ModuleName Vasama.Actions { $GraphJson } -ParameterFilter { $args[0] -eq 'graph' }

			{ (New-TestProject).ConanPackageId() } | Should -Throw '*more than one root'
		}

		It 'rejects a graph whose root is not a consumer' {
			$GraphJson = New-ConanGraphJson @{ '0' = 'conanfile.py' } @{
				'0' = @{ recipe = 'Cache'; package_id = 'abc123' }
			}
			Mock conan -ModuleName Vasama.Actions { $GraphJson } -ParameterFilter { $args[0] -eq 'graph' }

			{ (New-TestProject).ConanPackageId() } | Should -Throw '*missing consumer node'
		}
	}
}
