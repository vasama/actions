function Test-CxxProjectRandomFuzzing
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Mandatory, Position=0)]
		[CxxProjectFuzzing]$ProjectFuzzing,

		[string]$MergedCorpusDirectory,

		[Parameter(Mandatory)]
		[string]$CorpusOutputDirectory,

		[Parameter(Mandatory)]
		[string]$OutputDirectory,

		[string[]]$Options=$null,

		[Nullable[int]]$Parallelism=$null
	)

	$Parallelism = $Parallelism ?? [Environment]::ProcessorCount

	if (!$Options)
	{
		$Options = New-CxxFuzzingOptions
	}

	$CorpusOutputDirectory = (New-Item -ItemType Directory -Force $CorpusOutputDirectory).FullName
	$OutputDirectory = (New-Item -ItemType Directory -Force $OutputDirectory).FullName

	$Scripts = foreach ($TestName in $ProjectFuzzing.TestTargets)
	{
		$TestCorpusOutput = Join-Path $CorpusOutputDirectory $TestName
		$TestCorpusOutput = (New-Item -ItemType Directory -Force $TestCorpusOutput).FullName

		$Script = $ProjectFuzzing.CreateFuzzingScript(
			$TestName,
			$MergedCorpusDirectory,
			$TestCorpusOutput,
			(Join-Path $OutputDirectory "$TestName.log"),
			(Join-Path $OutputDirectory "$TestName.dat"),
			$Options)

		[PSCustomObject]@{
			Test = $TestName
			Script = $Script
		}
	}

	$Results = $Scripts | ForEach-Object -ThrottleLimit $Parallelism -Parallel `
	{
		return [PSCustomObject]@{
			TestName = $_.Test
			ExitCode = $_.Script.Invoke()
		}
	}

	$Status = $true
	foreach ($Failure in $Results | Where-Object { $_.ExitCode -ne 0 })
	{
		Write-Host "FAILURE: $Failure"
		$Status = $false
	}

	return $Status
}
