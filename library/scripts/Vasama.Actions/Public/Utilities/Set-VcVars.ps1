function Set-VcVars
{
	[CmdletBinding()]
	param
	(
		[string]$VsPath=$null
	)

	if (!$VsPath)
	{
		$VsPath = Find-VisualStudio
	}

	$VcVarsPath = Convert-Path -LiteralPath "$VsPath/VC/Auxiliary/Build/vcvarsall.bat"

	cmd /c "`"$VcVarsPath`" x64 > nul & set" | ForEach-Object `
	{
		if ($_ -match '^(.+?)=(.*)$')
		{
			Set-Item -Force -LiteralPath "ENV:$($Matches[1])" -Value $Matches[2]
		}
	}
}
