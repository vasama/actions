function Get-PlatformDefaultCompiler()
{
	if ($IsWindows)
	{
		return 'msvc'
	}

	if ($IsLinux)
	{
		return 'gcc'
	}

	if ($IsMacOS)
	{
		return 'clang'
	}

	throw 'Unsupported platform'
}
