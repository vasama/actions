function Update-ConanIndexRecipe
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
		[string]$ArchiveUrl,

		[Parameter(Mandatory)]
		[string]$ArchiveHash,

		[string]$RecipeUrl=$null
	)

	$Index.UpdatePackage(
		$PackageName,
		$PackageVersion,
		$ArchiveUrl,
		$ArchiveHash,
		$RecipeUrl)
}
