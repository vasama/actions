function Invoke-CxxProjectAnalysis
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project,

		[Parameter(Mandatory)]
		[string]$Analysis,

		[int]$Parallelism
	)

	$Project.Analyze($Analysis, $Parallelism)
}
