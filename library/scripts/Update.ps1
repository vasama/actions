#!/usr/bin/env pwsh

[CmdletBinding()]
param
(
	[switch]$Sandbox
)

$ErrorActionPreference = 'Stop'

if (!$Sandbox)
{
	& ([Environment]::ProcessPath) -NoProfile -File $PSCommandPath -Sandbox
}
else
{
	$ModuleRoot = "$PSScriptRoot/Vasama.Actions"
	$Module = Import-Module -PassThru "$ModuleRoot/Vasama.Actions.psm1"

	Update-ModuleManifest "$ModuleRoot/Vasama.Actions.psd1" `
		-FunctionsToExport ($Module.ExportedFunctions.Keys | Sort-Object)
}
