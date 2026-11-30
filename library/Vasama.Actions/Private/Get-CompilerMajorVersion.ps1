# Runs `<compiler> -dumpversion` (gcc, clang) or `<compiler> --version` (clang-cl) and returns the major version.
function Get-CompilerMajorVersion
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[string]$Executable
	)

	if ([IO.Path]::GetFileNameWithoutExtension($Executable) -like 'clang-cl*')
	{
		$Output = "$(& $Executable --version)"

		if ($Output -notmatch 'clang version (\d+)\.')
		{
			throw "Unable to detect the version of '$Executable'"
		}
	}
	else
	{
		$Output = "$(& $Executable -dumpversion)"

		if ($Output -notmatch '^(\d+)')
		{
			throw "Unable to detect the version of '$Executable'"
		}
	}

	return $Matches[1]
}

# Returns the output of `<compiler> --version` as a single string.
function Get-CompilerBanner
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[string]$Executable
	)

	return "$(& $Executable --version)"
}
