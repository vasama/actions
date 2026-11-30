function Publish-ConanIndexRecipe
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

		[Parameter(Mandatory)]
		[string]$Remote,

		[string]$PackageUser=$null,
		[string]$PackageChannel=$null
	)

	$Index.UploadPackage(
		$Remote,
		$PackageName,
		$PackageVersion,
		$PackageUser,
		$PackageChannel)
}
