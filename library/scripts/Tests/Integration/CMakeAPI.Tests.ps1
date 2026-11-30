BeforeDiscovery {
	. "$PSScriptRoot/Common.ps1"
	$Skip = !(Test-IntegrationTool cmake, ninja)
}

BeforeAll {
	. "$PSScriptRoot/Common.ps1"
	Import-Module $IntegrationModule -Force

	# Runs a script block in the module scope, where the module's classes are visible.
	function Invoke-CMakeAPI([string]$BuildDirectory, [scriptblock]$Action)
	{
		InModuleScope Vasama.Actions -Parameters @{ BuildDirectory = $BuildDirectory; Action = $Action } {
			& $Action ([CMakeAPI]::new($BuildDirectory))
		}
	}

	function Invoke-CMakeConfigure([string]$SourceDirectory, [string]$BuildDirectory)
	{
		# A single-configuration generator, also on Windows, where the default is Visual Studio:
		cmake -G Ninja -S $SourceDirectory -B $BuildDirectory *> $null
		$LASTEXITCODE | Should -Be 0 -Because 'the throwaway project should configure'
	}
}

AfterAll {
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'CMakeAPI' -Tag Integration -Skip:$Skip {
	BeforeAll {
		# A project without languages, so that configuring it needs no compiler.
		$SourceDirectory = New-Item -ItemType Directory -Force -Path "$TestDrive/source"
		Set-Content "$SourceDirectory/CMakeLists.txt" @'
cmake_minimum_required(VERSION 3.20)
project(CMakeAPITest LANGUAGES NONE)
add_custom_target(first)
add_custom_target(second)
'@
	}

	BeforeEach {
		$BuildDirectory = "$TestDrive/build-$([IO.Path]::GetRandomFileName())"
		New-Item -ItemType Directory -Path $BuildDirectory | Out-Null
	}

	Context 'constructor' {
		It 'throws when the build directory does not exist' {
			{ Invoke-CMakeAPI "$TestDrive/missing" { } } |
				Should -Throw "The build directory does not exist: '$TestDrive/missing'"
		}

		It 'throws when the build directory is a file' {
			$File = New-Item -ItemType File -Force -Path "$TestDrive/file"

			{ Invoke-CMakeAPI $File.FullName { } } | Should -Throw 'The build directory does not exist*'
		}

		It 'does not create anything in the build directory' {
			Invoke-CMakeAPI $BuildDirectory { }

			Get-ChildItem -Force $BuildDirectory | Should -BeNullOrEmpty
		}
	}

	Context 'Query' {
		It 'creates the query file' {
			Invoke-CMakeAPI $BuildDirectory { param($API) $API.Query('cache-v2') }

			"$BuildDirectory/.cmake/api/v1/query/cache-v2" | Should -Exist
		}

		It 'succeeds when the query file already exists' {
			Invoke-CMakeAPI $BuildDirectory { param($API) $API.Query('cache-v2') }
			Invoke-CMakeAPI $BuildDirectory { param($API) $API.Query('cache-v2') }

			"$BuildDirectory/.cmake/api/v1/query/cache-v2" | Should -Exist
		}

		It 'creates a query file that CMake answers' {
			Invoke-CMakeAPI $BuildDirectory { param($API) $API.Query('cache-v2') }
			Invoke-CMakeConfigure $SourceDirectory $BuildDirectory

			$Cache = Invoke-CMakeAPI $BuildDirectory { param($API) $API.GetLatest('cache-v2') }

			$Cache.kind | Should -Be 'cache'
			$Cache.entries.name | Should -Contain 'CMAKE_PROJECT_NAME'
			($Cache.entries | Where-Object name -EQ 'CMAKE_PROJECT_NAME').value | Should -Be 'CMakeAPITest'
		}
	}

	Context 'QueryCodemodel' {
		It 'creates the codemodel query file' {
			Invoke-CMakeAPI $BuildDirectory { param($API) $API.QueryCodemodel() }

			"$BuildDirectory/.cmake/api/v1/query/codemodel-v2" | Should -Exist
		}
	}

	Context 'after configuring with a codemodel query' {
		BeforeEach {
			Invoke-CMakeAPI $BuildDirectory { param($API) $API.QueryCodemodel() }
			Invoke-CMakeConfigure $SourceDirectory $BuildDirectory
		}

		It 'GetLatestCodemodel returns the codemodel of the project' {
			$Codemodel = Invoke-CMakeAPI $BuildDirectory { param($API) $API.GetLatestCodemodel() }

			$Codemodel.kind | Should -Be 'codemodel'
			$Codemodel.version.major | Should -Be 2
			# CMake reports the paths with forward slashes on Windows too:
			[IO.Path]::GetFullPath($Codemodel.paths.source) | Should -Be (Resolve-Path $SourceDirectory).Path
			[IO.Path]::GetFullPath($Codemodel.paths.build) | Should -Be (Resolve-Path $BuildDirectory).Path
			$Codemodel.configurations | Should -HaveCount 1
			$Codemodel.configurations[0].projects.name | Should -Be 'CMakeAPITest'
			$Codemodel.configurations[0].targets.name | Should -Contain 'first'
			$Codemodel.configurations[0].targets.name | Should -Contain 'second'
		}

		It 'GetLatest returns the same reply as GetLatestCodemodel' {
			$Codemodel = Invoke-CMakeAPI $BuildDirectory { param($API) $API.GetLatestCodemodel() }
			$Latest = Invoke-CMakeAPI $BuildDirectory { param($API) $API.GetLatest('codemodel-v2') }

			($Latest | ConvertTo-Json -Depth 32) | Should -Be ($Codemodel | ConvertTo-Json -Depth 32)
		}

		It 'Get reads an object referenced by a reply' {
			$Target = Invoke-CMakeAPI $BuildDirectory {
				param($API)
				$Codemodel = $API.GetLatestCodemodel()
				$Reference = $Codemodel.configurations[0].targets | Where-Object name -EQ 'first'
				$API.Get($Reference)
			}

			$Target.name | Should -Be 'first'
			$Target.type | Should -Be 'UTILITY'
		}

		It 'GetLatest ignores older reply indexes' {
			# CMake removes stale replies itself, so plant an older index that references a missing reply.
			$Reply = "$BuildDirectory/.cmake/api/v1/reply"
			Set-Content "$Reply/index-2000-01-01T00-00-00-0000.json" (
				@{ reply = @{ 'codemodel-v2' = @{ jsonFile = 'codemodel-v2-missing.json' } } } | ConvertTo-Json -Depth 4)

			$Codemodel = Invoke-CMakeAPI $BuildDirectory { param($API) $API.GetLatest('codemodel-v2') }

			$Codemodel.kind | Should -Be 'codemodel'
		}
	}
}
