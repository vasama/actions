function Test-PackageInfo
{
	[CmdletBinding(PositionalBinding=$false)]
	param(
		[string]$Path='.'
	)

	$PackageInfoFiles = @(Find-GitFiles -Path $Path -Pattern 'package_info.json')

	$Status = $true
	if ($PackageInfoFiles)
	{
		$PSNativeCommandUseErrorActionPreference = $false
		python "$script:ModuleRoot/Python/Conan/validate_package_info.py" `
			@PackageInfoFiles

		$Status = $LastExitCode -eq 0
	}

	return $Status
}
