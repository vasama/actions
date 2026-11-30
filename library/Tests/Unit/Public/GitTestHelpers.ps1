# Helpers for tests that need a real, throwaway git repository.

$script:GitTestEnvironment = @{
	# Isolate git from the user's and system configuration:
	GIT_CONFIG_GLOBAL = $null
	GIT_CONFIG_NOSYSTEM = '1'
	GIT_AUTHOR_NAME = 'Test'
	GIT_AUTHOR_EMAIL = 'test@example.invalid'
	GIT_COMMITTER_NAME = 'Test'
	GIT_COMMITTER_EMAIL = 'test@example.invalid'
}

function Enter-GitTestEnvironment([string]$Directory)
{
	$GlobalConfig = Join-Path $Directory 'gitconfig'
	Set-Content -Path $GlobalConfig -Value ''

	$Saved = @{}
	foreach ($Name in $script:GitTestEnvironment.Keys)
	{
		$Saved[$Name] = [Environment]::GetEnvironmentVariable($Name)
		$Value = $script:GitTestEnvironment[$Name] ?? $GlobalConfig
		[Environment]::SetEnvironmentVariable($Name, $Value)
	}
	return $Saved
}

function Exit-GitTestEnvironment([hashtable]$Saved)
{
	foreach ($Name in $Saved.Keys)
	{
		# Not SetEnvironmentVariable: PowerShell passes $null to it as an empty string, which leaves the variable set.
		if ($null -eq $Saved[$Name])
		{
			Remove-Item -LiteralPath "env:$Name" -ErrorAction Ignore
		}
		else
		{
			Set-Item -LiteralPath "env:$Name" -Value $Saved[$Name]
		}
	}
}

function New-GitTestRepository([string]$Path, [string]$Branch='main')
{
	$null = New-Item -ItemType Directory -Path $Path -Force
	git -C $Path init --quiet --initial-branch $Branch
	if ($LastExitCode -ne 0) { throw 'git init failed' }
	return (Resolve-Path $Path).Path
}

function Invoke-Git([string]$Repository)
{
	$Output = git -C $Repository @args
	if ($LastExitCode -ne 0) { throw "git $args failed" }
	return $Output
}

function Add-GitTestFile([string]$Repository, [string]$RelativePath, [string]$Content='content')
{
	$FullPath = Join-Path $Repository $RelativePath
	$null = New-Item -ItemType Directory -Path (Split-Path $FullPath) -Force
	Set-Content -Path $FullPath -Value $Content
	return $FullPath
}

function New-GitTestCommit([string]$Repository, [string]$Message, [string[]]$Files=@())
{
	foreach ($File in $Files)
	{
		$null = Add-GitTestFile $Repository $File $Message
		Invoke-Git $Repository add -- $File
	}
	Invoke-Git $Repository commit --quiet --allow-empty -m $Message
	return Invoke-Git $Repository rev-parse HEAD
}
