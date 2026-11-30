function Get-PlatformDefaultBuildSystem($Compiler)
{
	if ($IsWindows -and $Compiler -in @('msvc', 'clang-cl'))
	{
		return 'visual-studio'
	}
	else
	{
		return 'ninja'
	}
}
