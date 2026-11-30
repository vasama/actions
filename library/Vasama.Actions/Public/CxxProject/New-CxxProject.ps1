function New-CxxProject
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

		[string[]]$ConanProfiles=@()
	)

	if (!$Compiler)
	{
		$Compiler = Get-PlatformDefaultCompiler
	}

	if (!$BuildSystem)
	{
		$BuildSystem = Get-PlatformDefaultBuildSystem $Compiler
	}

	return [CxxProject]::new(
		$ProjectPath,
		$BuildSystem,
		$Compiler,
		$Configuration,
		$ConanProfiles,
		$Sanitizers)
}
