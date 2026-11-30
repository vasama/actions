[CmdletBinding()]
param
(
	# Test files or directories to run. Defaults to the whole Tests tree.
	[string[]]$Path = @($PSScriptRoot),

	# Only run tests with these tags.
	[string[]]$Tag = @(),

	# Skip tests with these tags, e.g. 'Integration' for the tests that build a Conan/CMake project.
	[string[]]$ExcludeTag = @(),

	# Write an NUnit result file and fail the process on test failures.
	[switch]$CI,

	# Fail when any test is skipped, e.g. because a tool the integration tests need is missing.
	[switch]$FailOnSkip,

	[string]$ResultPath = 'TestResults.xml',

	# Measure code coverage of the module.
	[switch]$Coverage,

	[string]$CoveragePath = 'Coverage.xml',

	# Skip the Python tests, which are run with pytest.
	[switch]$SkipPython,

	[string]$PythonResultPath = 'PythonTestResults.xml'
)

$ErrorActionPreference = 'Stop'

# Not '#Requires -Modules': with that, 'pwsh -File' discards the script's exit code.
Import-Module Pester -MinimumVersion 6.0

# Visible to the test files, which run in a child scope of this script.
$TestsRoot = $PSScriptRoot
$ModuleRoot = Convert-Path "$PSScriptRoot/../Vasama.Actions"

$Configuration = New-PesterConfiguration
$Configuration.Run.Path = $Path
$Configuration.Run.PassThru = $true
$Configuration.Output.Verbosity = 'Detailed'

if ($Tag)
{
	$Configuration.Filter.Tag = $Tag
}

# Tests tagged with a platform name only apply to that platform. They are left out elsewhere, not skipped,
# so that -FailOnSkip still catches missing tools:
$ExcludeTag += @(
	if (!$IsLinux) { 'Linux' }
	if (!$IsWindows) { 'Windows' }
	if (!$IsMacOS) { 'macOS' }
)

$Configuration.Filter.ExcludeTag = $ExcludeTag

if ($CI)
{
	$Configuration.TestResult.Enabled = $true
	$Configuration.TestResult.OutputFormat = 'NUnitXml'
	$Configuration.TestResult.OutputPath = $ResultPath
}

if ($Coverage)
{
	$Configuration.CodeCoverage.Enabled = $true
	$Configuration.CodeCoverage.Path = $ModuleRoot
	$Configuration.CodeCoverage.OutputPath = $CoveragePath
}

$Result = Invoke-Pester -Configuration $Configuration
$Failed = $Result.Result -ne 'Passed'

if ($FailOnSkip -and $Result.SkippedCount -gt 0)
{
	Write-Host "$($Result.SkippedCount) test(s) were skipped, which -FailOnSkip does not allow:"
	foreach ($Test in $Result.Skipped)
	{
		Write-Host "  $($Test.ExpandedPath)"
	}
	$Failed = $true
}

# Summarise the Pester results on the GitHub Actions run page:
if ($env:GITHUB_STEP_SUMMARY)
{
	$Summary = @(
		"### Pester: $(if ($Failed) { 'Failed' } else { 'Passed' })"
		''
		'| Passed | Failed | Skipped | Not run |'
		'|---|---|---|---|'
		"| $($Result.PassedCount) | $($Result.FailedCount) | $($Result.SkippedCount) | $($Result.NotRunCount) |"
	)

	if ($Result.Failed.Count -gt 0 -or $Result.FailedBlocksCount -gt 0)
	{
		$Summary += '', '**Failed:**', ''
		$Summary += $Result.Failed | ForEach-Object { "- ``$($_.ExpandedPath)``" }
		$Summary += $Result.FailedBlocks | ForEach-Object { "- ``$($_.Path -join '.')`` (block)" }
	}

	if ($FailOnSkip -and $Result.SkippedCount -gt 0)
	{
		$Summary += '', '**Skipped (not allowed):**', ''
		$Summary += $Result.Skipped | ForEach-Object { "- ``$($_.ExpandedPath)``" }
	}

	Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value ($Summary -join "`n")
}

if (!$SkipPython)
{
	$PytestArguments = @("$PSScriptRoot/Python")

	if ($CI)
	{
		$PytestArguments += '--junitxml', $PythonResultPath
	}

	# Keep the imported scripts from writing __pycache__ into the module tree:
	$PreviousDontWriteBytecode = $env:PYTHONDONTWRITEBYTECODE
	$env:PYTHONDONTWRITEBYTECODE = 1
	try
	{
		python -m pytest @PytestArguments
		$Failed = $Failed -or $LASTEXITCODE -ne 0
	}
	finally
	{
		$env:PYTHONDONTWRITEBYTECODE = $PreviousDontWriteBytecode
	}
}

# Set an exit code in either case, so that callers don't see one left over from a native command:
if ($CI)
{
	exit [int]$Failed
}
