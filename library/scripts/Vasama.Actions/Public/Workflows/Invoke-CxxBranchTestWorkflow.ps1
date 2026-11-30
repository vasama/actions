function Invoke-CxxBranchTestWorkflow
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$ProjectPath='.',

		[string]$BaseRef=$null,

		[string]$Config=$null,

		[string]$ClangFormatConfig=$null,

		# Skips the clang-format check of each commit.
		[switch]$SkipFormatting
	)

	$ProjectPath = Convert-Path -LiteralPath $ProjectPath
	$Script = Convert-Path "$script:ModuleRoot/Scripts/Test-CxxProjectBranchCommit.ps1"

	function Test-Branch([hashtable]$Parameters)
	{
		Test-GitBranch `
			-Path $ProjectPath `
			-BaseRef $BaseRef `
			-Script $Script `
			-ScriptParameters (@{ ProjectPath = $ProjectPath } + $Parameters)
	}

	# Lint
	Test-Branch @{ Lint = $true; ClangFormatConfig = $ClangFormatConfig; SkipFormatting = $SkipFormatting }

	# Test
	Test-Branch @{ Test = $true; Config = $Config }
}
