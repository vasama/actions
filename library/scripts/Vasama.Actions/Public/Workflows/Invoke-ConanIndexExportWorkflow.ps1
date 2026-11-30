function Invoke-ConanIndexExportWorkflow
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
		[string]$Remote,

		[string]$PackageUser=$null,
		[string]$PackageChannel=$null
	)

	if ($PackageChannel -and !$PackageUser)
	{
		throw '-PackageChannel requires -PackageUser.'
	}

	$Index = New-ConanIndex $IndexPath

	# conan export
	Export-ConanIndexRecipe $Index `
		-PackageName $PackageName `
		-PackageVersion $PackageVersion `
		-PackageUser $PackageUser `
		-PackageChannel $PackageChannel

	# conan upload
	Publish-ConanIndexRecipe $Index `
		-Remote $Remote `
		-PackageName $PackageName `
		-PackageVersion $PackageVersion `
		-PackageUser $PackageUser `
		-PackageChannel $PackageChannel
}
