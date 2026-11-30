$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$ModuleRoot = $PSScriptRoot

# Suppress unused variable warning:
$null = $ModuleRoot

. "$PSScriptRoot/Classes/ScriptWrapper.ps1"

. "$PSScriptRoot/Classes/CMakeAPI.ps1"
. "$PSScriptRoot/Classes/ConanIndex.ps1"

. "$PSScriptRoot/Classes/CxxProject.ps1"
. "$PSScriptRoot/Classes/CxxProjectCoverage.ps1"
. "$PSScriptRoot/Classes/CxxProjectFuzzing.ps1"

$Private = @(Get-ChildItem -LiteralPath "$PSScriptRoot/Private" -Filter *.ps1 -Recurse)
$Public  = @(Get-ChildItem -LiteralPath "$PSScriptRoot/Public"  -Filter *.ps1 -Recurse)

foreach ($Source in @($Private + $Public))
{
	. $Source.FullName
}

Export-ModuleMember -Function $Public.BaseName
