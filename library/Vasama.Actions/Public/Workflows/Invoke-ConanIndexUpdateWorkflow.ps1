function Invoke-ConanIndexUpdateWorkflow
{
	[CmdletBinding()]
	param
	(
		[string]$IndexPath='.',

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

	$Index = New-ConanIndex $IndexPath

	# python update_conan_recipe
	$Recipe = Update-ConanIndexRecipe $Index `
		-PackageName $PackageName `
		-PackageVersion $PackageVersion `
		-ArchiveUrl $ArchiveUrl `
		-ArchiveHash $ArchiveHash `
		-RecipeUrl $RecipeUrl

	# conan create
	$Index.CreatePackage($PackageName, $PackageVersion)

	# Create git commit:
	git -C $IndexPath add $Recipe.ConfigPath $Recipe.RecipePath
	git -C $IndexPath commit `
		--message "Add $PackageName/$PackageVersion" `
		--message "This commit was created by an automated process."
}
