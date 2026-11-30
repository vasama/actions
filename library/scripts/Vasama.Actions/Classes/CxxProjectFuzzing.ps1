$FileArtifactNameRegex = '[_a-zA-Z0-9]+'
$FileArtifactNameRegex = "$FileArtifactNameRegex([.-]$FileArtifactNameRegex)*"

function Test-FileArtifactName([string]$FileName)
{
	return $FileName -cmatch "^$FileArtifactNameRegex$"
}

class CxxProjectFuzzing
{
	[CxxProject]$_Project

	[hashtable]$_Targets

	[string[]]$TestTargets

	CxxProjectFuzzing([CxxProject]$Project)
	{
		$this._Project = $Project
		$this._Targets = $this._FindTestTargets();
		$this.TestTargets = $this._Targets.Keys
	}

	[PSCustomObject] _CreateFuzzingScript(
		[string]$TestName,
		[string]$InputCorpora,
		[string]$CorpusOutput,
		[string]$Output,
		[string]$Artifact,
		[string[]]$Options)
	{
		function Resolve-CorpusDirectory([string]$Corpus)
		{
			$Path = Convert-Path -LiteralPath $Corpus

			if (!(Test-Path -PathType Container -LiteralPath $Path))
			{
				throw "Corpus is not a directory: '$Corpus'"
			}

			$Path
		}

		$Arguments = @(
			'-runs=-1'
			'-print_final_stats=1'
			"-exact_artifact_path=$Artifact"
		)

		$Arguments += $Options
		$Arguments += Resolve-CorpusDirectory $CorpusOutput

		if ($InputCorpora)
		{
			$Arguments += Resolve-CorpusDirectory $InputCorpora
		}

		return $this._CreateScript($TestName, $Output, $Arguments)
	}

	[PSCustomObject] CreateFuzzingScript(
		[string]$TestName,
		[string]$InputCorpora,
		[string]$CorpusOutput,
		[string]$Output,
		[string]$Artifact,
		[string[]]$Options)
	{
		$Options = @('-runs=-1') + $Options

		return $this._CreateFuzzingScript(
			$TestName,
			$InputCorpora,
			$CorpusOutput,
			$Output,
			$Artifact,
			$Options)
	}

	[PSCustomObject] CreateMergeCorpusScript(
		[string]$TestName,
		[string]$MergedCorpora,
		[string]$NewCorpora,
		[string]$Output,
		[string]$Artifact,
		[string[]]$Options)
	{
		$Options = @('-merge=1') + $Options

		return $this._CreateFuzzingScript(
			$TestName,
			$MergedCorpora,
			$NewCorpora,
			$Output,
			$Artifact,
			$Options)
	}

#	[int] TestReplay([string]$TestName, [string]$Output, [string[]]$Options, [string[]]$TestInputs)
#	{
#		function Resolve-InputFile([string]$TestInput)
#		{
#			$Path = Convert-Path -LiteralPath $TestInput
#
#			if (!(Test-Path -PathType Leaf -LiteralPath $Path))
#			{
#				throw "Replay input is not a file: '$TestInput'"
#			}
#
#			$Path
#		}
#
#		$Arguments = @('-runs=0')
#		$Arguments += $Options
#		$Arguments += $TestInputs | ForEach-Object { Resolve-InputFile $_ }
#
#		return $this._Execute($TestName, $Output, $Arguments)
#	}

	[ScriptWrapper] _CreateScript([string]$TestName, [string]$Output, [string[]]$Arguments)
	{
		$Target = $this._Targets[$TestName]

		if (!$Target)
		{
			throw "Unknown fuzz test: '$TestName'"
		}

		function Test-FuzzTestArgument([string]$Argument)
		{
			if (!$Argument.StartsWith('-'))
			{
				return $false
			}

			if ($Argument.StartsWith('-runs='))
			{
				return $false
			}

			return $true
		}

		foreach ($TargetArgument in $Target.Arguments)
		{
			if (Test-FuzzTestArgument $TargetArgument)
			{
				$Arguments += $TargetArgument
			}
		}

		$Script =
		{
			param($Command, $Arguments, $WorkingDirectory, $Output)
			Push-Location -StackName vsm -LiteralPath $WorkingDirectory
			try
			{
				& $Command @Arguments *> $Output
				return $LastExitCode
			}
			finally
			{
				Pop-Location -StackName vsm
			}
		}

		$ScriptArguments = @(
			$Target.Command,
			$Arguments,
			$Target.WorkingDirectory,
			$Output
		)

		return [ScriptWrapper]::new($Script, $ScriptArguments)
	}

	[hashtable] _FindTestTargets()
	{
		$Project = $this._Project
		$Targets = @{}

		foreach ($Test in $this._CMakeTestInfo().tests)
		{
			$Command = Convert-Path -LiteralPath $Test.command[0]
			$Target = (Get-Item -LiteralPath $Command).BaseName

			if (!$Target)
			{
				throw "Fuzz test has no command: '$($Test.name)'"
			}

			if (!(Test-FileArtifactName $Target))
			{
				throw "Fuzz test target name is not valid: '$Target'"
			}

			$WorkingDirectory = ($Test.properties | Where-Object name -eq 'WORKING_DIRECTORY' | Select-Object -First 1).value
			$WorkingDirectory = $WorkingDirectory ?? $Project._BuildDirectory

			$Targets[$Target] = [PSCustomObject]@{
				Command = $Command
				Arguments = @($Test.command | Select-Object -Skip 1)
				WorkingDirectory = $WorkingDirectory
			}
		}

		return $Targets
	}

	[PSCustomObject] _CMakeTestInfo()
	{
		$Project = $this._Project

		$Json = Invoke-WithWorkingDirectory $Project._ProjectPath {
			ctest --preset $Project._CMakePreset -L '^fuzz-test$' --show-only=json-v1
		}

		return ConvertFrom-Json "$Json"
	}
}
