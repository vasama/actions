BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force
	. "$PSScriptRoot/GitTestHelpers.ps1"

	$script:SavedEnvironment = Enter-GitTestEnvironment $TestDrive

	# Creates a script, outside the repository, that records the state of each
	# commit it is invoked on. Fails on commits whose subject matches $FailOn.
	function New-RecordingScript([string]$Directory, [string]$FailOn='^$')
	{
		$LogPath = Join-Path $Directory 'log.jsonl'
		$ScriptPath = Join-Path $Directory 'record.ps1'

		Set-Content -Path $ScriptPath -Value @"
`$Entry = @{
	Commit = git rev-parse HEAD
	Subject = git log -1 --format=%s
	Files = @(git ls-files)
	Arguments = @(`$args)
	Location = (Get-Location).Path
}
ConvertTo-Json -Compress -Depth 5 `$Entry | Add-Content -Path '$LogPath'
if (`$Entry.Subject -match '$FailOn') { throw "Failing on `$(`$Entry.Subject)" }
"@
		return @{ Script = $ScriptPath; Log = $LogPath }
	}

	function Read-RecordingLog([string]$LogPath)
	{
		if (!(Test-Path $LogPath)) { return @() }
		return @(Get-Content $LogPath | ForEach-Object { ConvertFrom-Json $_ })
	}
}

AfterAll {
	Exit-GitTestEnvironment $script:SavedEnvironment
}

Describe 'Test-GitBranch' {
	BeforeEach {
		$WorkDirectory = Join-Path $TestDrive ([Guid]::NewGuid())
		$Repository = New-GitTestRepository "$WorkDirectory/repo"
		$Recorder = New-RecordingScript $WorkDirectory

		$Base = New-GitTestCommit $Repository 'base' @('base.txt')

		Push-Location $Repository
	}

	AfterEach {
		Pop-Location
	}

	Context 'on a feature branch' {
		BeforeEach {
			Invoke-Git $Repository switch --quiet -c feature
			$Commits = @(
				New-GitTestCommit $Repository 'first' @('first.txt')
				New-GitTestCommit $Repository 'second' @('second.txt')
				New-GitTestCommit $Repository 'third' @('third.txt')
			)
		}

		It 'runs the script on each commit since the base branch, in order' {
			$null = Test-GitBranch -Script $Recorder.Script

			$Log = Read-RecordingLog $Recorder.Log
			$Log.Commit | Should -Be $Commits
			$Log.Subject | Should -Be @('first', 'second', 'third')
		}

		It 'checks out the tree of each commit' {
			$null = Test-GitBranch -Script $Recorder.Script

			$Log = Read-RecordingLog $Recorder.Log
			$Log[0].Files | Should -Be @('base.txt', 'first.txt')
			$Log[1].Files | Should -Be @('base.txt', 'first.txt', 'second.txt')
			$Log[2].Files | Should -Be @('base.txt', 'first.txt', 'second.txt', 'third.txt')
		}

		It 'runs the script from the repository root' {
			$null = Test-GitBranch -Script $Recorder.Script

			(Read-RecordingLog $Recorder.Log).Location | Should -Be (@($Repository) * 3)
		}

		It 'leaves the branch unchanged on success' {
			$null = Test-GitBranch -Script $Recorder.Script

			Invoke-Git $Repository branch --show-current | Should -Be 'feature'
			Invoke-Git $Repository rev-parse HEAD | Should -Be $Commits[-1]
			Invoke-Git $Repository status --porcelain | Should -BeNullOrEmpty
		}

		It 'forwards remaining arguments to the script' {
			$Arguments = @('plain', 'with space', "single'quote", 'double"quote', '$dollar', '-Flag')

			$null = Test-GitBranch -Script $Recorder.Script @Arguments

			foreach ($Entry in Read-RecordingLog $Recorder.Log)
			{
				$Entry.Arguments | Should -Be $Arguments
			}
		}

		It 'resolves a script path relative to the current directory' {
			$Relative = [IO.Path]::GetRelativePath($Repository, $Recorder.Script)

			$null = Test-GitBranch -Script $Relative

			(Read-RecordingLog $Recorder.Log).Count | Should -Be 3
		}

		It 'only runs the script on commits after an explicit base ref' {
			$null = Test-GitBranch -Script $Recorder.Script -BaseRef $Commits[0]

			(Read-RecordingLog $Recorder.Log).Subject | Should -Be @('second', 'third')
		}

		It 'throws and stops at the first commit where the script fails' {
			$Recorder = New-RecordingScript $WorkDirectory -FailOn '^second$'

			{ $null = Test-GitBranch -Script $Recorder.Script 2>&1 } | Should -Throw

			(Read-RecordingLog $Recorder.Log).Subject | Should -Be @('first', 'second')

			# The rebase is left stopped at the failing commit for inspection:
			Test-Path (Join-Path $Repository '.git/rebase-merge') | Should -BeTrue
			Invoke-Git $Repository rev-parse HEAD | Should -Be $Commits[1]
		}

		It 'throws and stops when the script exits with a non-zero exit code' {
			$FailingScript = Join-Path $WorkDirectory 'exit.ps1'
			Set-Content -Path $FailingScript -Value 'if ((git log -1 --format=%s) -eq "second") { exit 3 }'

			{ $null = Test-GitBranch -Script $FailingScript 2>&1 } | Should -Throw

			Test-Path (Join-Path $Repository '.git/rebase-merge') | Should -BeTrue
			Invoke-Git $Repository rev-parse HEAD | Should -Be $Commits[1]
		}

		It 'succeeds when the script exits with exit code zero' {
			$ExitScript = Join-Path $WorkDirectory 'exit.ps1'
			Set-Content -Path $ExitScript -Value 'exit 0'

			$null = Test-GitBranch -Script $ExitScript

			Invoke-Git $Repository branch --show-current | Should -Be 'feature'
		}

		It 'succeeds when a tolerated native command failed earlier in the script' {
			$ExitScript = Join-Path $WorkDirectory 'tolerated.ps1'
			Set-Content -Path $ExitScript -Value @'
$PSNativeCommandUseErrorActionPreference = $false
git show-ref --verify --quiet refs/heads/does-not-exist
$global:LASTEXITCODE = 0
'@

			$null = Test-GitBranch -Script $ExitScript

			Invoke-Git $Repository branch --show-current | Should -Be 'feature'
		}

		It 'operates on the repository given by -Path' {
			Push-Location $WorkDirectory
			try
			{
				$null = Test-GitBranch -Path './repo' -Script './record.ps1'
			}
			finally
			{
				Pop-Location
			}

			(Read-RecordingLog $Recorder.Log).Commit | Should -Be $Commits
			(Read-RecordingLog $Recorder.Log).Location | Should -Be (@($Repository) * 3)
		}

		Context 'with -ScriptParameters' {
			BeforeEach {
				# Records the parameters that the script was bound with:
				$ParameterScript = Join-Path $WorkDirectory 'parameters.ps1'
				$ParameterLog = Join-Path $WorkDirectory 'parameters.jsonl'
				Set-Content -Path $ParameterScript -Value @"
[CmdletBinding(PositionalBinding=`$false)]
param
(
	[string]`$Text,
	[switch]`$Flag,
	[int]`$Number,
	[string[]]`$List,
	[Parameter(ValueFromRemainingArguments)]
	[string[]]`$Rest
)
`$Entry = @{
	Text = `$Text
	Flag = `$Flag.IsPresent
	Number = `$Number
	List = @(`$List)
	Rest = @(`$Rest)
	Bound = @(`$PSBoundParameters.Keys | Sort-Object)
}
ConvertTo-Json -Compress -Depth 5 `$Entry | Add-Content -Path '$ParameterLog'
"@
			}

			It 'binds the parameters by name on each commit' {
				$null = Test-GitBranch -Script $ParameterScript -ScriptParameters @{ Text = 'value'; Number = 42 }

				$Log = Read-RecordingLog $ParameterLog
				$Log.Count | Should -Be 3
				foreach ($Entry in $Log)
				{
					$Entry.Text | Should -Be 'value'
					$Entry.Number | Should -Be 42
					$Entry.Bound | Should -Be @('Number', 'Text')
				}
			}

			It 'passes a switch that is <_>' -ForEach @($true, $false) {
				$null = Test-GitBranch -Script $ParameterScript -ScriptParameters @{ Flag = [switch]$_ }

				(Read-RecordingLog $ParameterLog).Flag | Should -Be (@($_) * 3)
			}

			It 'passes a switch given as a boolean' {
				$null = Test-GitBranch -Script $ParameterScript -ScriptParameters @{ Flag = $true }

				(Read-RecordingLog $ParameterLog).Flag | Should -Be (@($true) * 3)
			}

			It 'passes values that look like parameter names or need quoting' {
				$Values = @('-Flag', 'with space', "single'quote", 'double"quote', '$dollar', '')

				$null = Test-GitBranch -Script $ParameterScript -ScriptParameters @{ List = $Values; Text = '-Number' }

				foreach ($Entry in Read-RecordingLog $ParameterLog)
				{
					$Entry.List | Should -Be $Values
					$Entry.Text | Should -Be '-Number'
					$Entry.Flag | Should -BeFalse
				}
			}

			It 'passes a single element array' {
				$null = Test-GitBranch -Script $ParameterScript -ScriptParameters @{ List = @('only') }

				foreach ($Entry in Read-RecordingLog $ParameterLog)
				{
					@($Entry.List) | Should -Be @('only')
				}
			}

			It 'passes the positional arguments after the parameters' {
				$null = Test-GitBranch -Script $ParameterScript -ScriptParameters @{ Text = 'named' } 'first' '-Second'

				foreach ($Entry in Read-RecordingLog $ParameterLog)
				{
					$Entry.Text | Should -Be 'named'
					$Entry.Rest | Should -Be @('first', '-Second')
				}
			}

			It 'binds no parameters by default' {
				$null = Test-GitBranch -Script $ParameterScript

				foreach ($Entry in Read-RecordingLog $ParameterLog)
				{
					$Entry.Bound | Should -BeNullOrEmpty
				}
			}

			It 'throws when the script has no such parameter' {
				$StrictScript = Join-Path $WorkDirectory 'strict.ps1'
				Set-Content -Path $StrictScript -Value @"
[CmdletBinding()]
param([string]`$Text)
Add-Content -Path '$ParameterLog' -Value '{}'
"@

				{ $null = Test-GitBranch -Script $StrictScript -ScriptParameters @{ Missing = 1 } 2>&1 } |
					Should -Throw

				Read-RecordingLog $ParameterLog | Should -BeNullOrEmpty
				Test-Path (Join-Path $Repository '.git/rebase-merge') | Should -BeTrue
			}
		}

		It 'does not leave VSM_GIT_BRANCH_DATA set' {
			$null = Test-GitBranch -Script $Recorder.Script
			$env:VSM_GIT_BRANCH_DATA | Should -BeNullOrEmpty

			$Recorder = New-RecordingScript $WorkDirectory -FailOn 'first'
			{ $null = Test-GitBranch -Script $Recorder.Script 2>&1 } | Should -Throw
			$env:VSM_GIT_BRANCH_DATA | Should -BeNullOrEmpty
		}
	}

	Context 'base ref selection' {
		It 'prefers <Preferred> over <Others>' -ForEach @(
			@{ Preferred = 'develop'; Others = @('main', 'master') }
			@{ Preferred = 'main'; Others = @('master') }
		) {
			# Each candidate base branch is one commit further along, so the
			# number of tested commits identifies the selected base:
			Invoke-Git $Repository switch --quiet --detach
			foreach ($Name in @($Preferred) + $Others)
			{
				Invoke-Git $Repository branch --force $Name $Base
			}
			Invoke-Git $Repository switch --quiet $Preferred
			$null = New-GitTestCommit $Repository 'preferred-only'
			Invoke-Git $Repository switch --quiet -c feature
			$null = New-GitTestCommit $Repository 'feature'

			$null = Test-GitBranch -Script $Recorder.Script

			(Read-RecordingLog $Recorder.Log).Subject | Should -Be 'feature'
		}

		It 'falls back to master' {
			Invoke-Git $Repository branch --move main master
			Invoke-Git $Repository switch --quiet -c feature
			$null = New-GitTestCommit $Repository 'feature'

			$null = Test-GitBranch -Script $Recorder.Script

			(Read-RecordingLog $Recorder.Log).Subject | Should -Be 'feature'
		}

		It 'selects the base branch of the repository given by -Path' {
			Invoke-Git $Repository switch --quiet -c feature
			$null = New-GitTestCommit $Repository 'feature'

			# The current directory has no default base branch:
			$Other = New-GitTestRepository "$WorkDirectory/other" -Branch trunk
			$null = New-GitTestCommit $Other 'other'
			Push-Location $Other
			try
			{
				$null = Test-GitBranch -Path $Repository -Script $Recorder.Script
			}
			finally
			{
				Pop-Location
			}

			(Read-RecordingLog $Recorder.Log).Subject | Should -Be 'feature'
		}

		It 'throws when no default base branch exists' {
			Invoke-Git $Repository branch --move main trunk

			{ Test-GitBranch -Script $Recorder.Script } | Should -Throw 'Unable to select default base ref'
			Read-RecordingLog $Recorder.Log | Should -BeNullOrEmpty
		}
	}
}
