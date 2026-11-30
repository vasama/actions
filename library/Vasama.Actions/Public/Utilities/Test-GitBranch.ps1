function Test-GitBranch
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[string]$Path='.',
		[string]$BaseRef=$null,

		[Parameter(Mandatory)]
		[string]$Script=$null,

		# Named parameters, splatted into the script:
		[hashtable]$ScriptParameters=@{},

		# Positional arguments, splatted into the script after the named parameters:
		[Parameter(ValueFromRemainingArguments)]
		[string[]]$ScriptArguments=@()
	)

	function Select-BaseRef
	{
		function Test-Branch([string]$BranchName)
		{
			$PSNativeCommandUseErrorActionPreference = $false
			git -C $Path show-ref --verify --quiet "refs/heads/$BranchName"
			return $LastExitCode -eq 0
		}

		foreach ($Candidate in @('develop', 'main', 'master'))
		{
			if (Test-Branch $Candidate)
			{
				return $Candidate
			}
		}

		throw 'Unable to select default base ref'
	}

	# git runs the exec command through sh:
	function Format-ShellArgument([string]$Argument)
	{
		return "'$($Argument -replace "'", "'\''")'"
	}

	$Path = Convert-Path -LiteralPath $Path
	$Script = Convert-Path -LiteralPath $Script

	if (!$BaseRef)
	{
		$BaseRef = Select-BaseRef
	}

	$PowerShell = Format-ShellArgument (Find-PowerShell)
	$EntryPoint = Format-ShellArgument ("$script:ModuleRoot/Scripts/Test-GitBranchCommit.ps1")

	$Parameters = @{}
	foreach ($Name in $ScriptParameters.Keys)
	{
		$Value = $ScriptParameters[$Name]
		$Parameters[$Name] = $Value -is [switch] ? $Value.IsPresent : $Value
	}

	$Invocation = @{ Script = $Script; Parameters = $Parameters; Arguments = $ScriptArguments }
	$ExecScript = "$PowerShell -NoProfile -File $EntryPoint"

	$ENV:VSM_GIT_BRANCH_DATA = ConvertTo-Json -Compress -Depth 100 $Invocation

	try
	{
		git -C $Path rebase $BaseRef --exec $ExecScript
	}
	finally
	{
		$ENV:VSM_GIT_BRANCH_DATA = $null
	}
}