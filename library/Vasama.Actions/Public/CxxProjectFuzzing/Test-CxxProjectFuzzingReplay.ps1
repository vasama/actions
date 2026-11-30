function Test-CxxProjectFuzzingReplay
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProjectFuzzing]$ProjectFuzzing,

		[Nullable[int]]$Parallelism=$null
	)

	$Parallelism = $Parallelism ?? [Environment]::ProcessorCount

	$Results = $ProjectFuzzing.TestTargets | ForEach-Object -ThrottleLimit $Parallelism -Parallel `
	{
		$TestName = $_

		return [PSCustomObject]@{
			TestName = $TestName
			ExitCode = $ProjectFuzzing.Test($TestName)
		}
	}

	foreach ($Failure in $Results | Where-Object { $_.ExitCode -ne 0 })
	{
	}
}
