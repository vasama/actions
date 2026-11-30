function New-CxxFuzzingOptions
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[string]$CorpusPath=$null,
		[string]$OutputPath=$null,
		[string]$ArtifactPath=$null,

		[Nullable[int]]$TotalTimeLimit=$null,
		[Nullable[int]]$TestTimeLimit=$null,
		[Nullable[int]]$TestMemoryLimit=$null
	)

	$Options = @()

	if ($TotalTimeLimit)
	{
		$Options += "-max_total_time=$TotalTimeLimit"
	}

	if ($TestTimeLimit)
	{
		$Options += "-timeout=$TestTimeLimit"
	}

	if ($TestMemoryLimit)
	{
		$Options += "-rss_limit_mb=$TestMemoryLimit"
	}

	return , $Options
}
