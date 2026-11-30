function New-CxxProjectFuzzing
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project
	)

	return [CxxProjectFuzzing]::new($Project)
}
