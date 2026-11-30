function New-CxxProjectCoverage
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project
	)

	return [CxxProjectCoverage]::new($Project)
}
