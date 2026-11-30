function Invoke-CxxProjectConfiguration
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project,

		[string[]]$Definitions=@(),

		[switch]$WarningsAsErrors
	)

	$Project.CMakeConfigure($Definitions, $WarningsAsErrors)
}
