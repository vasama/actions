class CxxProject
{
	[string]$_ProjectPath

	[string]$_BuildSystem
	[string]$_Compiler
	[string]$_Configuration
	[string]$_Architecture
	[string[]]$_Sanitizers

	[string[]]$_ConanSettings
	[string[]]$_ConanProfiles

	[string]$_ConanPreset
	[string[]]$_ConanOptions

	[string]$_CMakePreset
	[string]$_BuildDirectory

	CxxProject(
		[string]$ProjectPath,
		[string]$BuildSystem,
		[string]$Compiler,
		[string]$Configuration,
		[string[]]$ConanProfiles,
		[string[]]$Sanitizers)
	{
		if (!(Test-Path -PathType Container -LiteralPath $ProjectPath))
		{
			throw 'The specified project directory does not exist'
		}

		if ($BuildSystem -notin @('ninja', 'visual-studio'))
		{
			throw "Unsupported build system: '$BuildSystem'"
		}

		if ($Compiler -notin @('gcc', 'clang', 'clang-cl', 'msvc'))
		{
			throw "Unsupported compiler: '$Compiler'"
		}

		if ($BuildSystem -eq 'visual-studio' -and $Compiler -eq 'clang')
		{
			throw 'Visual Studio does not support Clang, use Clang-CL instead'
		}

		foreach ($Sanitizer in $Sanitizers)
		{
			if ($Sanitizer -notin @('asan', 'ubsan'))
			{
				throw "Unsupported sanitizer: '$Sanitizer'"
			}
		}

		$Architecture = Get-ConanArchitecture

		$this._ProjectPath = Convert-Path -LiteralPath $ProjectPath
		$this._Architecture = $Architecture
		$this._BuildSystem = $BuildSystem
		$this._Compiler = $Compiler
		$this._Configuration = $Configuration
		$this._Sanitizers = $Sanitizers

		$this._ConanInitialize($ConanProfiles)
	}

	[void] _ConanInitializeCMakeToolchain()
	{
		$Options = $this._ConanOptions

		$ConanProfileJson = conan profile show @Options --format=json
		$ConanProfileInfo = ConvertFrom-Json $ConanProfileJson

		$HostProfile = $ConanProfileInfo.host

		function Update-Preset([string]$Tag)
		{
			if ($Tag -cmatch '^(\w+)\.(\w+)$')
			{
				$Key = $Matches[2]
				switch ($Matches[1])
				{
					'const'
					{
						return $Key
					}

					'settings'
					{
						return $HostProfile.settings.$Key
					}
				}
			}

			throw "Unsupported Conan tag: '$Tag'"
		}

		$Preset = ''
		$HasBuildTypeTag = $false

		foreach ($Tag in $HostProfile.conf.'tools.cmake.cmake_layout:build_folder_vars')
		{
			if ($Tag -eq 'settings.build_type')
			{
				$HasBuildTypeTag = $true
			}

			if ($Preset)
			{
				$Preset = "$Preset-"
			}

			$Preset = "$Preset$((Update-Preset $Tag).ToLowerInvariant())"
		}

		$BuildDirectory = Join-Path $this._ProjectPath 'build'
		$BuildDirectory = Join-Path $BuildDirectory $Preset

		if (!$HasBuildTypeTag)
		{
			$BuildDirectory = Join-Path $BuildDirectory $HostProfile.settings.build_type
		}

		$this._ConanPreset = $Preset
		$this._CMakePreset = "conan-$Preset"
		$this._BuildDirectory = $BuildDirectory
	}

	[void] _ConanInitialize([string[]]$UserConanProfiles)
	{
		$Architecture = $this._Architecture
		$BuildSystem = $this._BuildSystem
		$Compiler = $this._Compiler
		$Configuration = $this._Configuration
		$Sanitizers = $this._Sanitizers

		$ConanSettings = @("build_type=$Configuration")
		$ConanProfiles = @('vsm-host', "vsm-$Compiler")

		$ConanProfileRoot = Convert-Path -LiteralPath "$script:ModuleRoot/Data/Conan/Profiles"

		function Add-ConanProfile($ProfileName)
		{
			$ProfilePath = Convert-Path `
				-ErrorAction SilentlyContinue `
				-LiteralPath "$ConanProfileRoot/$ProfileName"

			if ($? -and (Test-Path -PathType Leaf -LiteralPath $ProfilePath))
			{
				Set-Variable -Scope 1 -Name ConanProfiles -Value ($ConanProfiles + $ProfilePath)
			}
		}

		Add-ConanProfile 'tags-prologue'
		Add-ConanProfile "$BuildSystem"
		Add-ConanProfile "$BuildSystem-$Compiler"

		Add-ConanProfile 'tags-compiler'
		Add-ConanProfile "$Compiler"
		Add-ConanProfile "$Compiler-$Architecture"

		foreach ($Sanitizer in $Sanitizers)
		{
			if (!(Test-Path -PathType Leaf -LiteralPath "$ConanProfileRoot/$Compiler-$Sanitizer"))
			{
				throw "$Sanitizer is not supported with $Compiler"
			}

			Add-ConanProfile "$Sanitizer"
			Add-ConanProfile "$Compiler-$Sanitizer"
		}

		$ConanProfiles += $UserConanProfiles

		Add-ConanProfile 'tags-epilogue'

		$ConanOptions = @($ConanSettings | ForEach-Object { "-s=$_" })
		$ConanOptions += @($ConanProfiles | ForEach-Object { "-pr=$_" })

		$this._ConanOptions = $ConanOptions
		$this._ConanInitializeCMakeToolchain()
	}

	[string] ConanPackageId()
	{
		$ConanOptions = $this._ConanOptions

		$ConanGraphJson = conan graph info --format json @ConanOptions $this._ProjectPath
		$ConanGraphInfo = (ConvertFrom-Json -AsHashtable "$ConanGraphJson")['graph']

		$ConanGraphRoot = $ConanGraphInfo['root']
		if ($ConanGraphRoot.Count -ne 1)
		{
			throw 'Invalid Conan graph - contains more than one root'
		}

		$ConanGraphNode = $ConanGraphInfo['nodes'][@($ConanGraphRoot.Keys)[0]]
		if ($ConanGraphNode.recipe -ne 'Consumer')
		{
			throw 'Invalid Conan graph - missing consumer node'
		}

		return $ConanGraphNode['package_id']
	}

	[void] ConanInstall([string[]]$Build)
	{
		$ConanOptions = $this._ConanOptions
		$ConanBuildOptions = @($Build | ForEach-Object { "-b=$_" })
		conan install @ConanOptions @ConanBuildOptions $this._ProjectPath | Out-Host
	}

	[void] CMakeConfigure([string[]]$Definitions, [bool]$WarningsAsErrors)
	{
		$CMakeArguments = $()

		if ($WarningsAsErrors)
		{
			$CMakeArguments += @('-Werror=dev')
		}

		$CMakeArguments += @($Definitions | ForEach-Object { "-D$_" })

		Invoke-WithWorkingDirectory $this._ProjectPath {
			cmake --preset $this._CMakePreset @CMakeArguments | Out-Host
		}
	}

	[void] CMakeBuild()
	{
		Invoke-WithWorkingDirectory $this._ProjectPath {
			cmake --build --preset $this._CMakePreset | Out-Host
		}
	}

	[void] CMakeTest([bool]$OutputOnFailure)
	{
		$CTestArguments = @()

		if ($OutputOnFailure)
		{
			$CTestArguments += @('--output-on-failure')
		}

		Invoke-WithWorkingDirectory $this._ProjectPath {
			ctest --preset $this._CMakePreset @CTestArguments | Out-Host
		}
	}

	[CMakeAPI] CMakeAPI()
	{
		return [CMakeAPI]::new($this._BuildDirectory)
	}

	[PSCustomObject[]] Analyze([string]$Analysis, [int]$Parallelism)
	{
		$AnalysisScript = "$script:ModuleRoot/CxxAnalysisScripts/$($this._Compiler)-$Analysis.ps1"

		if (!(Test-Path -PathType Leaf -LiteralPath $AnalysisScript))
		{
			throw "Unsupported analysis: '$Analysis'"
		}

		if ($this._BuildSystem -ne 'ninja')
		{
			throw 'Analyses require using ninja'
		}

		. $AnalysisScript

		$CompileCommandsFile = "$($this._BuildDirectory)/compile_commands.json"
		$CompileCommands = ConvertFrom-Json (Get-Content -Raw -LiteralPath $CompileCommandsFile)

		$AnalysisInvocations = $CompileCommands | ForEach-Object {
			[PSCustomObject]@{
				CompileCommand = $_
				Expression = Format-AnalysisExpression $this._BuildDirectory $_
			}
		}

		$Job = $AnalysisInvocations |
			ForEach-Object -AsJob -ThrottleLimit $Parallelism -Parallel {
				Push-Location -StackName vsm -LiteralPath $_.CompileCommand.directory

				try
				{
					$Output = Invoke-Expression $_.Expression
				}
				finally
				{
					Pop-Location -StackName vsm
				}

				return @{
					Expression = $_;
					ExitCode = $LastExitCode;
					Output = $Output;
				}
			}

		while ($Job.State -eq 'Running')
		{
			$JobCount = $Job.ChildJobs.Count
			$Completed = @($job.ChildJobs | Where-Object State -in 'Completed', 'Failed', 'Stopped').Count

			Write-Progress `
				-Activity Analyzing `
				-Status "$Completed / $JobCount" `
				-PercentComplete ($Completed / $JobCount * 100)
		}
		Write-Progress -Activity Analyzing -Completed

		$Results = $Job | Receive-Job -Wait -AutoRemoveJob
		return $Results | Where-Object { $_.ExitCode -ne 0 }
	}
}
