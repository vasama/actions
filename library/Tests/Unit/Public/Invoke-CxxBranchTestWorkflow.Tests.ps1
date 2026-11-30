BeforeDiscovery {
	. "$TestsRoot/ClangFormat.ps1"
	$SkipClangFormat = !(Test-ClangFormat)
}

BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force
	. "$PSScriptRoot/GitTestHelpers.ps1"

	$script:SavedEnvironment = Enter-GitTestEnvironment $TestDrive

	$DefaultConfig = Convert-Path "$ModuleRoot/Data/clang-format.yaml"

	# Source that no reasonable style leaves unchanged:
	$Unformatted = "int  f( int x ){return x;}`n"

	function New-StyleConfig([string]$Style)
	{
		$Path = Join-Path $TestDrive "$([Guid]::NewGuid()).clang-format"
		Set-Content -Path $Path -Value "BasedOnStyle: $Style"
		return $Path
	}

	function Format-Source([string]$Source, [string]$Config)
	{
		$Output = $Source | clang-format --style=file:$Config --assume-filename=file.cpp
		if ($LastExitCode -ne 0) { throw 'clang-format failed' }
		return ($Output -join "`n") + "`n"
	}

	function New-SourceCommit([string]$Repository, [string]$Message, [hashtable]$Files)
	{
		foreach ($File in $Files.Keys)
		{
			$FullPath = Add-GitTestFile $Repository $File
			Set-Content -NoNewline -Path $FullPath -Value $Files[$File]
			Invoke-Git $Repository add -- $File
		}
		Invoke-Git $Repository commit --quiet -m $Message
		return Invoke-Git $Repository rev-parse HEAD
	}

	function Get-RebaseState([string]$Repository)
	{
		return @{
			InProgress = Test-Path (Join-Path $Repository '.git/rebase-merge')
			Head = Invoke-Git $Repository rev-parse HEAD
		}
	}
}

AfterAll {
	Exit-GitTestEnvironment $script:SavedEnvironment
}

# A branch that passes the lint goes on to be built and tested, which the integration tests cover.
# These tests use branches that fail the lint.
Describe 'Invoke-CxxBranchTestWorkflow lint' -Skip:$SkipClangFormat {
	BeforeAll {
		$Config = New-StyleConfig LLVM
		$Formatted = Format-Source $Unformatted $Config

		$OtherConfig = New-StyleConfig GNU
		$OtherFormatted = Format-Source $Unformatted $OtherConfig

		$OtherFormatted | Should -Not -Be $Formatted

		$SavedSetupScript = $env:VSM_CXX_PROJECT_SETUP

		# Records that the test of a commit started:
		$SetupScript = "$TestDrive/setup.ps1"
		$SetupLog = "$TestDrive/setup.log"
		Set-Content -Path $SetupScript -Value "git rev-parse HEAD | Add-Content -Path '$SetupLog'"

		function Invoke-FailingWorkflow([hashtable]$Parameters)
		{
			{ Invoke-CxxBranchTestWorkflow @Parameters 2>&1 | Out-Null } | Should -Throw
			$SetupLog | Should -Not -Exist -Because 'no commit should be tested after a lint failure'
		}
	}

	AfterAll {
		$env:VSM_CXX_PROJECT_SETUP = $SavedSetupScript
	}

	BeforeEach {
		$env:VSM_CXX_PROJECT_SETUP = $SetupScript
		Remove-Item $SetupLog -ErrorAction Ignore

		$Repository = New-GitTestRepository (Join-Path $TestDrive ([Guid]::NewGuid()))
		# Every commit checks the whole tree, so the base has no sources:
		$null = New-SourceCommit $Repository 'base' @{ 'readme.txt' = 'base' }
		Invoke-Git $Repository switch --quiet -c feature
	}

	It 'stops at the first unformatted commit without testing any commit' {
		$Commits = @(
			New-SourceCommit $Repository 'good' @{ 'good.cpp' = $Formatted }
			New-SourceCommit $Repository 'bad' @{ 'bad.cpp' = $Unformatted }
			New-SourceCommit $Repository 'worse' @{ 'worse.cpp' = $Unformatted }
		)

		Invoke-FailingWorkflow @{ ProjectPath = $Repository; ClangFormatConfig = $Config }

		$State = Get-RebaseState $Repository
		$State.InProgress | Should -BeTrue
		$State.Head | Should -Be $Commits[1]
	}

	It 'fails on an unformatted commit that a later commit fixes' {
		$Commits = @(
			New-SourceCommit $Repository 'bad' @{ 'a.cpp' = $Unformatted }
			New-SourceCommit $Repository 'fix' @{ 'a.cpp' = $Formatted }
		)

		Invoke-FailingWorkflow @{ ProjectPath = $Repository; ClangFormatConfig = $Config }

		(Get-RebaseState $Repository).Head | Should -Be $Commits[0]
	}

	It 'only lints the commits after -BaseRef' {
		$Commits = @(
			New-SourceCommit $Repository 'bad' @{ 'a.cpp' = $Unformatted }
			New-SourceCommit $Repository 'fix' @{ 'a.cpp' = $Formatted }
			New-SourceCommit $Repository 'bad again' @{ 'b.cpp' = $Unformatted }
		)

		Invoke-FailingWorkflow @{ ProjectPath = $Repository; BaseRef = $Commits[0]; ClangFormatConfig = $Config }

		(Get-RebaseState $Repository).Head | Should -Be $Commits[2]
	}

	It 'uses the style of -ClangFormatConfig' {
		$Commits = @(
			New-SourceCommit $Repository 'other style' @{ 'a.cpp' = $OtherFormatted }
			New-SourceCommit $Repository 'bad' @{ 'b.cpp' = $Unformatted }
		)

		Invoke-FailingWorkflow @{ ProjectPath = $Repository; ClangFormatConfig = $Config }
		(Get-RebaseState $Repository).Head | Should -Be $Commits[0]

		Invoke-Git $Repository rebase --abort

		Invoke-FailingWorkflow @{ ProjectPath = $Repository; ClangFormatConfig = $OtherConfig }
		(Get-RebaseState $Repository).Head | Should -Be $Commits[1]
	}

	It 'uses the module style by default' {
		$Commits = @(
			New-SourceCommit $Repository 'default style' @{ 'a.cpp' = (Format-Source $Unformatted $DefaultConfig) }
			New-SourceCommit $Repository 'bad' @{ 'b.cpp' = $Unformatted }
		)

		Invoke-FailingWorkflow @{ ProjectPath = $Repository }

		(Get-RebaseState $Repository).Head | Should -Be $Commits[1]
	}

	It 'only lints the project in a subdirectory of the repository' {
		$Commits = @(
			New-SourceCommit $Repository 'outside' @{ 'project/a.cpp' = $Formatted; 'other/b.cpp' = $Unformatted }
			New-SourceCommit $Repository 'inside' @{ 'project/c.cpp' = $Unformatted }
		)

		Invoke-FailingWorkflow @{ ProjectPath = "$Repository/project"; ClangFormatConfig = $Config }

		(Get-RebaseState $Repository).Head | Should -Be $Commits[1]
	}

	It 'defaults to the current directory' {
		$Commit = New-SourceCommit $Repository 'bad' @{ 'bad.cpp' = $Unformatted }

		Push-Location $Repository
		try
		{
			Invoke-FailingWorkflow @{ ClangFormatConfig = $Config }
		}
		finally
		{
			Pop-Location
		}

		(Get-RebaseState $Repository).Head | Should -Be $Commit
	}

	It 'resolves a relative project path' {
		$Commit = New-SourceCommit $Repository 'bad' @{ 'bad.cpp' = $Unformatted }

		Push-Location (Split-Path $Repository)
		try
		{
			Invoke-FailingWorkflow @{ ProjectPath = "./$(Split-Path -Leaf $Repository)"; ClangFormatConfig = $Config }
		}
		finally
		{
			Pop-Location
		}

		(Get-RebaseState $Repository).Head | Should -Be $Commit
	}

	It 'throws when the project path does not exist' {
		{ Invoke-CxxBranchTestWorkflow "$TestDrive/missing" } | Should -Throw
		$SetupLog | Should -Not -Exist
	}
}

# Needs no clang-format: the check is skipped.
Describe 'Invoke-CxxBranchTestWorkflow -SkipFormatting' {
	BeforeAll {
		$SavedSetupScript = $env:VSM_CXX_PROJECT_SETUP

		# Records that the test of a commit started, then stops it before the build:
		$SetupScript = "$TestDrive/skip-setup.ps1"
		$SetupLog = "$TestDrive/skip-setup.log"
		Set-Content -Path $SetupScript -Value "git rev-parse HEAD | Add-Content -Path '$SetupLog'; throw 'stop'"
	}

	AfterAll {
		$env:VSM_CXX_PROJECT_SETUP = $SavedSetupScript
	}

	BeforeEach {
		$env:VSM_CXX_PROJECT_SETUP = $SetupScript
		Remove-Item $SetupLog -ErrorAction Ignore

		$Repository = New-GitTestRepository (Join-Path $TestDrive ([Guid]::NewGuid()))
		$null = New-SourceCommit $Repository 'base' @{ 'readme.txt' = 'base' }
		Invoke-Git $Repository switch --quiet -c feature
	}

	It 'goes on to test an unformatted commit' {
		$Commit = New-SourceCommit $Repository 'bad' @{ 'bad.cpp' = $Unformatted }

		{ Invoke-CxxBranchTestWorkflow $Repository -SkipFormatting 2>&1 | Out-Null } | Should -Throw

		Get-Content $SetupLog | Should -Be $Commit
	}
}
