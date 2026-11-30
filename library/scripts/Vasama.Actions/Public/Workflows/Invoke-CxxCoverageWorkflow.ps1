function Invoke-CxxCoverageWorkflow
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$ProjectPath='.',

		[string]$Configuration='Debug',

		[string]$Html=$null,
		[string]$Json=$null,
		[string]$Summary=$null,

		[switch]$IncludeTestCode,

		[string[]]$ConanBuild=@()
	)

	$CoverageProfile = Convert-Path -LiteralPath "$script:ModuleRoot/Data/Conan/Profiles/coverage"

	$Project = New-CxxProject `
		-ProjectPath $ProjectPath `
		-Compiler clang `
		-Configuration $Configuration `
		-ConanProfiles $CoverageProfile

	# conan install
	Install-CxxConanDependencies $Project -Build $ConanBuild

	# Initialize CMake file API query:
	$Project.CMakeAPI().QueryCodemodel()

	# cmake
	Invoke-CxxProjectConfiguration $Project -WarningsAsErrors

	# cmake --build
	Invoke-CxxProjectBuild $Project

	$ProjectCoverage = New-CxxProjectCoverage $Project

	# ctest
	Measure-CxxCoverage $ProjectCoverage

	[string[]]$IgnoreRegexes = @()

	if (!$IncludeTestCode) {
		$Separator = [System.IO.Path]::DirectorySeparatorChar
		$IgnoreRegexes += [regex]::Escape("${Separator}test${Separator}")
	}

	if ($Html)
	{
		# llvm-cov show
		Format-CxxCoverage $ProjectCoverage `
			-OutputPath $Html `
			-IgnoreRegexes $IgnoreRegexes
	}

	if ($Json)
	{
		Export-CxxCoverage $ProjectCoverage `
			-OutputPath $Json `
			-IgnoreRegexes $IgnoreRegexes
	}

	if ($Summary -or (!$Html -and !$Json))
	{
		Show-CxxCoverage $ProjectCoverage `
			-OutputPath $Summary `
			-IgnoreRegexes $IgnoreRegexes
	}
}
