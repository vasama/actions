function Invoke-WithWorkingDirectory
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[string]$Path,

		[Parameter(Mandatory)]
		[ScriptBlock]$Action
	)

	$Path = Convert-Path -LiteralPath $Path

	if (!(Test-Path -PathType Container -LiteralPath $Path))
	{
		throw "Path not found: '$Path'"
	}

	try
	{
		Push-Location -StackName vsm -LiteralPath $Path
		& $Action
	}
	finally
	{
		Pop-Location -StackName vsm
	}
}
