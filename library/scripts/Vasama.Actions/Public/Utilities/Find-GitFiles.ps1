function Find-GitFiles
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[string]$Path='.',

		[Parameter(Mandatory)]
		[string[]]$Pattern
	)

	$Path = Convert-Path -LiteralPath $Path
	$PathSpec = @($Pattern | ForEach-Object { ":(glob)**/$_" })

	# Git writes the file names in UTF-8, which PowerShell decodes with the console encoding, e.g.
	# a code page on Windows:
	$ConsoleEncoding = [Console]::OutputEncoding
	try
	{
		[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
		$Files = (git -C $Path ls-files -z -- @PathSpec) -split "`0"
	}
	finally
	{
		[Console]::OutputEncoding = $ConsoleEncoding
	}

	return $Files `
		| Where-Object { $_ } `
		| ForEach-Object { [IO.Path]::GetFullPath([IO.Path]::Join($Path, $_)) }
}
