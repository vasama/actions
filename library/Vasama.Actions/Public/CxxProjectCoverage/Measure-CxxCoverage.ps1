function Measure-CxxCoverage
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProjectCoverage]$ProjectCoverage
	)

	$ProjectCoverage.Measure()
}
