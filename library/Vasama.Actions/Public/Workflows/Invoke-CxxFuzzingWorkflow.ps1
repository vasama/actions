function Invoke-CxxFuzzingWorkflow
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$ProjectPath='.',

		[Parameter(Mandatory)]
		[string]$Compiler=$null,

		[string]$BuildSystem=$null,
		[string]$Configuration='Debug',
		[string[]]$Sanitizers=@(),

		[string]$MergedCorpusDirectory,
		[string]$CorpusOutputDirectory,
		[string]$OutputDirectory,

		[Nullable[int]]$TotalTimeLimit=$null,
		[Nullable[int]]$TestTimeLimit=$null,
		[Nullable[int]]$TestMemoryLimit=$null,

		[Nullable[int]]$Parallelism=$null,

		[string[]]$ConanBuild=@()
	)

	if (!$CorpusOutputDirectory)
	{
		$CorpusOutputDirectory = 'fuzzing/corpus'
	}

	if (!$OutputDirectory)
	{
		$OutputDirectory = 'fuzzing/output'
	}

	$FuzzingOptions = New-CxxFuzzingOptions `
		-TotalTimeLimit ($TotalTimeLimit ?? 300) `
		-TestTimeLimit ($TestTimeLimit ?? 30) `
		-TestMemoryLimit $TestMemoryLimit

	$ConanProfilesRoot = "$script:ModuleRoot/Data/Conan/Profiles"
	$FuzzingProfile = Convert-Path -LiteralPath "$ConanProfilesRoot/fuzzing"
	$CompilerFuzzingProfile = Convert-Path -LiteralPath "$ConanProfilesRoot/$Compiler-fuzzing"

	$Project = New-CxxProject `
		-ProjectPath $ProjectPath `
		-BuildSystem $BuildSystem `
		-Compiler $Compiler `
		-Configuration $Configuration `
		-Sanitizers $Sanitizers `
		-ConanProfiles $FuzzingProfile, $CompilerFuzzingProfile

	# conan install
	Install-CxxConanDependencies $Project -Build $ConanBuild

	# cmake
	Invoke-CxxProjectConfiguration $Project -WarningsAsErrors

	# cmake --build
	Invoke-CxxProjectBuild $Project

	$ProjectFuzzing = New-CxxProjectFuzzing $Project

	Test-CxxProjectRandomFuzzing $ProjectFuzzing `
		-MergedCorpusDirectory $MergedCorpusDirectory `
		-CorpusOutputDirectory $CorpusOutputDirectory `
		-OutputDirectory $OutputDirectory `
		-Options $FuzzingOptions `
		-Parallelism $Parallelism
}
