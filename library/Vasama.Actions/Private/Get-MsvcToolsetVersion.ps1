# Reads the default MSVC toolset of a Visual Studio installation, e.g. 14.44.35207,
# and returns the Conan msvc compiler version (194) and the runtime version used by clang (v144).
function Get-MsvcToolsetVersion
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[string]$VsPath
	)

	$VersionFile = Join-Path $VsPath 'VC/Auxiliary/Build/Microsoft.VCToolsVersion.default.txt'
	$Version = (Get-Content -Raw -LiteralPath $VersionFile).Trim()

	if ($Version -notmatch '^14\.(\d)\d*\.')
	{
		throw "Unsupported MSVC toolset version: '$Version'"
	}

	# Both follow Conan's mappings in conan/tools/microsoft/visual.py (_vcvars_versions):
	# - msvc compiler.version 19A is toolset 14.A (cl 19.44 ships with toolset 14.44).
	# - clang compiler.runtime_version v14A is toolset 14.A, so 14.4x is v144 (VS 17) and 14.5x is v145 (VS 18).
	#   This is not the MSBuild platform toolset, which is still v143 for 14.4x.
	return [PSCustomObject]@{
		Toolset = $Version
		CompilerVersion = "19$($Matches[1])"
		RuntimeVersion = "v14$($Matches[1])"
	}
}
