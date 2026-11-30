function Export-ConanIndexRecipe
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[ConanIndex]$Index,

		[Parameter(Mandatory)]
		[string]$PackageName,

		[Parameter(Mandatory)]
		[string]$PackageVersion,

		[string]$PackageUser=$null,
		[string]$PackageChannel=$null
	)

	$Index.ExportPackage($PackageName, $PackageVersion, $PackageUser, $PackageChannel)
}
