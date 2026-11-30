function Test-CxxProject
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project,

		[switch]$Quiet
	)

	$Project.CMakeTest(!$Quiet)
}
