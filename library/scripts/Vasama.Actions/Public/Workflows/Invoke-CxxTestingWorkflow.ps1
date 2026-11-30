function Invoke-CxxTestingWorkflow
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$ProjectPath='.',

		[string]$BuildSystem=$null,
		[string]$Compiler=$null,
		[string]$Configuration='Debug',
		[string[]]$Sanitizers=@(),

		[string[]]$ConanBuild=@()
	)

	$Project = New-CxxProject `
		-ProjectPath $ProjectPath `
		-BuildSystem $BuildSystem `
		-Compiler $Compiler `
		-Configuration $Configuration `
		-Sanitizers $Sanitizers

	# conan install
	Install-CxxConanDependencies $Project -Build $ConanBuild

	# cmake
	Invoke-CxxProjectConfiguration $Project -WarningsAsErrors

	# cmake --build
	Invoke-CxxProjectBuild $Project

	# ctest
	Test-CxxProject $Project
}
