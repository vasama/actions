function Install-CxxConanDependencies
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[CxxProject]$Project,

		[string[]]$Build=@()
	)

	$Project.ConanInstall($Build)
}
