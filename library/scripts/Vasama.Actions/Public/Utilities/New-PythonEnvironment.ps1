function New-PythonEnvironment
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[string]$Path,

		# Defaults to the requirements of the module's own Python scripts.
		[string]$Requirements="$script:ModuleRoot/Python/Conan/requirements.txt"
	)

	if ($IsWindows)
	{
		$SystemPython = 'python'
		$BinPath = "$Path/Scripts"
	}
	else
	{
		$SystemPython = 'python3'
		$BinPath = "$Path/bin"
	}

	if ($Requirements)
	{
		$Requirements = Convert-Path -LiteralPath $Requirements
	}

	& $SystemPython -m venv $Path
	. "$BinPath/Activate.ps1"

	if ($Requirements)
	{
		python -m pip install --quiet --disable-pip-version-check -r $Requirements
	}
}
