function Get-ConanPackageId
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$ProjectPath='.',

		[string]$BuildSystem=$null,
		[string]$Compiler=$null,
		[string]$Configuration='Debug',
		[string[]]$Sanitizers=@()
	)

	$Project = New-CxxProject `
		-ProjectPath $ProjectPath `
		-BuildSystem $BuildSystem `
		-Compiler $Compiler `
		-Configuration $Configuration `
		-Sanitizers $Sanitizers

	return $Project.ConanPackageId()
}