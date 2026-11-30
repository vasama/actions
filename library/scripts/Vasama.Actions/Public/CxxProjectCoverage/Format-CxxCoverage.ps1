function Format-CxxCoverage
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProjectCoverage]$ProjectCoverage,

		[Parameter(Mandatory)]
		[string]$OutputPath,

		[string[]]$IgnoreRegexes=@()
	)

	$ProjectCoverage.Format($OutputPath, $IgnoreRegexes)
}
