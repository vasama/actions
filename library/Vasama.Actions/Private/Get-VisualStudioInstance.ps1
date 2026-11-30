# Returns the vswhere description of the latest Visual Studio with the C++ tools, or $null if there is none.
function Get-VisualStudioInstance
{
	if (!$IsWindows)
	{
		return $null
	}

	$VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'

	if (!(Test-Path -PathType Leaf -LiteralPath $VsWhere))
	{
		return $null
	}

	$Json = "$(& $VsWhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json)"

	return @(ConvertFrom-Json $Json) | Select-Object -First 1
}
