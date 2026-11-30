function Export-CxxCoverage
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

	$ProjectCoverage.Export($OutputPath, $IgnoreRegexes)
}
