function Show-CxxCoverage
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProjectCoverage]$ProjectCoverage,

		[string]$OutputPath=$null,

		[string[]]$IgnoreRegexes=@()
	)

	$ProjectCoverage.Show($OutputPath, $IgnoreRegexes)
}
