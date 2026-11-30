class CxxProjectCoverage
{
	[CxxProject]$_Project

	[string]$_ProfileDirectory
	[string]$_ProfileDataFile

	[string]$_SourceDirectory
	[string]$_BuildDirectory

	[string[]]$_Objects

	CxxProjectCoverage([CxxProject]$Project)
	{
		$this._Project = $Project
		$this._ProfileDirectory = Join-Path $Project._BuildDirectory 'vsm-coverage'
		$this._ProfileDataFile = Join-Path $this._ProfileDirectory 'coverage.profdata'

		$API = $Project.CMakeAPI()
		$Codemodel = $API.GetLatestCodemodel()

		$this._SourceDirectory = [System.IO.Path]::GetFullPath($Codemodel.paths.source)
		$this._BuildDirectory = [System.IO.Path]::GetFullPath($Codemodel.paths.build)

		$Objects = $this._CollectObjects($API, $Codemodel)

		if (!$Objects)
		{
			throw 'The CMake code model contains no binaries'
		}

		$this._Objects = $Objects
	}

	[void] Measure()
	{
		if (Test-Path -LiteralPath $this._ProfileDirectory)
		{
			Remove-Item -Recurse -Force -LiteralPath $this._ProfileDirectory
		}

		New-Item -ItemType Directory -Force -Path $this._ProfileDirectory

		try
		{
			$ENV:LLVM_PROFILE_FILE = "$(Convert-Path -LiteralPath $this._ProfileDirectory)/%p-%m.profraw"

			$this._Project.CMakeTest($false)
		}
		finally
		{
			$ENV:LLVM_PROFILE_FILE = $null
		}

		$Profiles = Get-ChildItem -LiteralPath $this._ProfileDirectory -Filter '*.profraw'
		$Profiles = @($Profiles | ForEach-Object FullName)

		if (!$Profiles)
		{
			throw "No coverage data was produced by the test run"
		}

		llvm-profdata merge --sparse -o $this._ProfileDataFile @Profiles
	}

	[void] Show([string]$OutputPath, [string[]]$IgnoreRegexes)
	{
		$this._Generate('report', $OutputPath, $IgnoreRegexes, @('--format=text'))
	}

	[void] Format([string]$OutputPath, [string[]]$IgnoreRegexes)
	{
		if (!$OutputPath)
		{
			throw 'Output path must be specified for llvm-cov show'
		}

		$this._Generate(
			'show',
			$null,
			$IgnoreRegexes,
			@('--format=html', '--show-branches=count', "--output-dir=$OutputPath"))
	}

	[void] Export([string]$OutputPath, [string[]]$IgnoreRegexes)
	{
		if (!$OutputPath)
		{
			throw 'Output path must be specified for llvm-cov export'
		}

		$this._Generate('export', $OutputPath, $IgnoreRegexes, @('--format=text'))
	}

	[void] _Generate(
		[string]$Command,
		[string]$OutputPath,
		[string[]]$IgnoreRegexes,
		[string[]]$Options)
	{
		$IgnoreRegex = "^$([regex]::Escape($($this._BuildDirectory)))"

		$Arguments = @(
			$Command,
			"--sources=$($this._SourceDirectory)",
			"--instr-profile=$($this._ProfileDataFile)",
			"--ignore-filename-regex=$IgnoreRegex"
		)

		$Arguments += @($this._Objects | ForEach-Object { "--object=$_" })

		if ($IgnoreRegexes)
		{
			$Arguments += @($IgnoreRegexes | ForEach-Object { "--ignore-filename-regex=$IgnoreRegexes" })
		}

		$Arguments += $Options

		if ($OutputPath)
		{
			llvm-cov @Arguments | Out-File -LiteralPath $OutputPath
		}
		else
		{
			llvm-cov @Arguments | Out-Host
		}
	}

	[string[]] _CollectObjects([CMakeAPI]$API, $Codemodel)
	{
		$Configuration = $this._Project._Configuration

		$CodemodelConfiguration =
			$Codemodel.configurations | Where-Object name -eq $Configuration

		if (!$CodemodelConfiguration)
		{
			throw "CMake code model missing configuration '$Configuration'"
		}

		$Objects = @()
		foreach ($TargetReference in $CodemodelConfiguration.targets)
		{
			$Target = $API.Get($TargetReference)

			if ($Target.type -notin @('EXECUTABLE', 'SHARED_LIBRARY', 'MODULE_LIBRARY'))
			{
				continue
			}

			foreach ($Artifact in $Target.artifacts)
			{
				$Path = [System.IO.Path]::GetFullPath($Artifact.path, $Codemodel.paths.build)

				# Import libraries and debug information files are also listed as artifacts on Windows:
				$IsBinary = !$global:IsWindows -or [System.IO.Path]::GetExtension($Path) -in @('.exe', '.dll')

				if ($IsBinary -and (Test-Path -PathType Leaf -LiteralPath $Path))
				{
					# TODO: Should this throw instead?
					$Objects += $Path
				}
			}
		}

		return $Objects
	}
}
