BeforeDiscovery {
	. "$PSScriptRoot/Common.ps1"
	$Skip = !(Test-IntegrationCompiler $IntegrationDefaultCompiler)
}

BeforeAll {
	. "$PSScriptRoot/Common.ps1"
	Import-Module $IntegrationModule -Force

	$SavedConanHome = $env:CONAN_HOME
	$WorkDirectory = New-IntegrationDirectory
}

AfterAll {
	$env:CONAN_HOME = $SavedConanHome
	Remove-Item -Recurse -Force $WorkDirectory -ErrorAction Ignore
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'CxxProject on a Conan/CMake project' -Tag Integration -Skip:$Skip {
	BeforeAll {
		$ConanHome = Initialize-TestConanHome "$WorkDirectory/conan"
		$ProjectPath = Copy-TestProject "$WorkDirectory/project"

		# Ninja on Windows too, for the compilation database:
		$Compiler = $IntegrationDefaultCompiler
		$Preset = $IsWindows ? "vsm-ninja-$Compiler-debug" : "vsm-$Compiler-debug"

		function New-TestProject([string]$Configuration = 'Debug')
		{
			New-CxxProject $ProjectPath -BuildSystem ninja -Compiler $Compiler -Configuration $Configuration
		}
	}

	Context 'Conan home' {
		It 'is the throwaway directory' {
			conan config home | Should -Be $ConanHome
		}

		It 'has the module settings installed' {
			"$ConanHome/settings_user.yml" | Should -Exist
		}

		It 'has the generated profiles' {
			Get-ChildItem "$ConanHome/profiles" | ForEach-Object Name | Should -Contain 'vsm-host'
			Get-ChildItem "$ConanHome/profiles" | ForEach-Object Name | Should -Contain "vsm-$Compiler"
			Get-Content "$ConanHome/profiles/default" | Should -Contain "include(vsm-$Compiler)"
		}

		It 'has generated profiles that Conan accepts' {
			foreach ($Profile in Get-ChildItem "$ConanHome/profiles")
			{
				conan profile show -pr $Profile.Name *> $null
				$LASTEXITCODE | Should -Be 0 -Because $Profile.Name
			}
		}

		It 'declares the CMake on the PATH' {
			"$(cmake --version)" -match 'cmake version (\d+\.\d+\.\d+)' | Should -BeTrue
			Get-Content "$ConanHome/profiles/vsm-host" | Should -Contain "cmake/$($Matches[1])"
		}

		It 'has the test recipes exported' {
			conan list 'arith/1.0' --format json | ConvertFrom-Json -AsHashtable |
				ForEach-Object { $_['Local Cache'].Keys } | Should -Contain 'arith/1.0'
		}
	}

	Context 'before installing dependencies' {
		It 'derives the preset and build directory from the real profiles' {
			$Project = New-TestProject

			$Project._ConanPreset | Should -Be $Preset
			$Project._CMakePreset | Should -Be "conan-$Preset"
			$Project._BuildDirectory | Should -Be ([IO.Path]::Join($ProjectPath, 'build', $Preset))
		}

		It 'computes a package id' {
			Get-ConanPackageId $ProjectPath -BuildSystem ninja -Compiler $Compiler | Should -Match '^[0-9a-f]{40}$'
		}

		It 'computes the same package id each time' {
			(New-TestProject).ConanPackageId() | Should -Be (New-TestProject).ConanPackageId()
		}

		It 'computes a different package id for another configuration' {
			(New-TestProject Release).ConanPackageId() | Should -Not -Be (New-TestProject Debug).ConanPackageId()
		}

		It 'fails to install a dependency that has no binary' {
			{ Install-CxxConanDependencies (New-TestProject) } | Should -Throw
		}
	}

	Context 'after building' {
		BeforeAll {
			$Project = New-TestProject
			$BuildDirectory = $Project._BuildDirectory

			Install-CxxConanDependencies $Project -Build missing

			$Project.CMakeAPI().QueryCodemodel()
			Invoke-CxxProjectConfiguration $Project -WarningsAsErrors
			Invoke-CxxProjectBuild $Project
		}

		It 'generates the CMake presets' {
			"$BuildDirectory/generators/CMakePresets.json" | Should -Exist
			"$ProjectPath/CMakeUserPresets.json" | Should -Exist
		}

		It 'writes the CMake file API reply' {
			"$BuildDirectory/.cmake/api/v1/query/codemodel-v2" | Should -Exist
			Get-ChildItem "$BuildDirectory/.cmake/api/v1/reply" -Filter 'index-*.json' | Should -Not -BeNullOrEmpty
		}

		It 'reads the CMake code model' {
			$Codemodel = $Project.CMakeAPI().GetLatestCodemodel()

			$Codemodel.configurations.name | Should -Be 'Debug'
			$Codemodel.configurations.targets.name | Should -Contain 'test_project_tests'
		}

		It 'writes the compilation database' {
			$CompileCommands = Get-Content -Raw "$BuildDirectory/compile_commands.json" | ConvertFrom-Json
			# Normalizes the directory separators on Windows:
			$CompileCommands.file | ForEach-Object { [IO.Path]::GetFullPath($_) } |
				Should -Contain ([IO.Path]::Join($ProjectPath, 'test', 'main.cpp'))
		}

		It 'builds the test executable' {
			Get-TestExecutablePath $BuildDirectory test_project_tests | Should -Exist
		}

		It 'passes the tests' {
			{ Test-CxxProject $Project } | Should -Not -Throw
		}

		It 'installs again from the Conan cache' {
			{ Install-CxxConanDependencies $Project } | Should -Not -Throw
		}
	}

	Context 'with a failing test' {
		BeforeAll {
			$Project = New-TestProject

			Invoke-CxxProjectConfiguration $Project -Definitions 'TEST_PROJECT_FAILING_TEST=ON'
			Invoke-CxxProjectBuild $Project
		}

		It 'throws from Test-CxxProject' {
			{ Test-CxxProject $Project -Quiet } | Should -Throw
		}
	}
}
