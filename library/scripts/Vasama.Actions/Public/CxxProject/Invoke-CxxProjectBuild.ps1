function Invoke-CxxProjectBuild
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project
	)

	$Project.CMakeBuild()
}
