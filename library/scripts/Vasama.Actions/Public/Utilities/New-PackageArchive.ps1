function New-PackageArchive
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$Path='.',

		[Parameter(Mandatory)]
		[string]$ArchivePath,

		[switch]$Force
	)

	$Options = @()

	if ($Force)
	{
		$Options += @('--overwrite')
	}

	python "$script:ModuleRoot/Python/Conan/make_package_archive.py" `
		--package-path $Path `
		--archive-path $ArchivePath `
		@Options
}
