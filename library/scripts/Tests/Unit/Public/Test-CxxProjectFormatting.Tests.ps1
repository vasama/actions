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

	# Returns the source as clang-format formats it with the given config,
	# so that the tests do not depend on the details of the style.
	function Format-Source([string]$Source, [string]$Config)
	{
		$Output = $Source | clang-format --style=file:$Config --assume-filename=file.cpp
		if ($LastExitCode -ne 0) { throw 'clang-format failed' }
		return ($Output -join "`n") + "`n"
	}

	function Add-CommittedSource([string]$Repository, [string]$RelativePath, [string]$Content)
	{
		$FullPath = Add-GitTestFile $Repository $RelativePath
		Set-Content -NoNewline -Path $FullPath -Value $Content
		Invoke-Git $Repository add -- $RelativePath
		Invoke-Git $Repository commit --quiet -m $RelativePath
	}
}

AfterAll {
	Exit-GitTestEnvironment $script:SavedEnvironment
}

Describe 'Test-CxxProjectFormatting' -Skip:$SkipClangFormat {
	BeforeAll {
		$Config = New-StyleConfig LLVM
		$Formatted = Format-Source $Unformatted $Config

		$OtherConfig = New-StyleConfig GNU
		$OtherFormatted = Format-Source $Unformatted $OtherConfig

		# The style tests are meaningless if both styles agree:
		$OtherFormatted | Should -Not -Be $Formatted
	}

	BeforeEach {
		$Repository = New-GitTestRepository (Join-Path $TestDrive ([Guid]::NewGuid()))
	}

	It 'returns true when all sources are formatted' {
		Add-CommittedSource $Repository 'source/a.cpp' $Formatted
		Add-CommittedSource $Repository 'include/a.hpp' $Formatted

		Test-CxxProjectFormatting $Repository -Config $Config | Should -BeTrue
	}

	It 'returns false when a source is not formatted' {
		Add-CommittedSource $Repository 'source/a.cpp' $Formatted
		Add-CommittedSource $Repository 'source/b.cpp' $Unformatted

		Test-CxxProjectFormatting $Repository -Config $Config 2>$null | Should -BeFalse
	}

	It 'reports only the unformatted file' {
		Add-CommittedSource $Repository 'source/good.cpp' $Formatted
		Add-CommittedSource $Repository 'source/bad.cpp' $Unformatted

		$Diagnostics = (Test-CxxProjectFormatting $Repository -Config $Config 2>&1 |
			Where-Object { $_ -is [Management.Automation.ErrorRecord] }) -join "`n"

		$Diagnostics | Should -Match 'bad\.cpp'
		$Diagnostics | Should -Not -Match 'good\.cpp'
	}

	It 'returns only a boolean' {
		Add-CommittedSource $Repository 'a.cpp' $Unformatted

		$Result = @(Test-CxxProjectFormatting $Repository -Config $Config 2>$null)

		$Result.Count | Should -Be 1
		$Result[0] | Should -BeOfType [bool]
	}

	It 'checks files with the extension <_>' -ForEach @('.h', '.c', '.i', '.hpp', '.cpp', '.ipp') {
		Add-CommittedSource $Repository "file$_" $Unformatted

		Test-CxxProjectFormatting $Repository -Config $Config 2>$null | Should -BeFalse
	}

	It 'ignores files with the extension <_>' -ForEach @('.txt', '.py', '.cc', '.cxx', '.hh', '.json') {
		Add-CommittedSource $Repository "file$_" $Unformatted

		Test-CxxProjectFormatting $Repository -Config $Config | Should -BeTrue
	}

	It 'returns true when there are no sources' {
		$null = New-GitTestCommit $Repository 'files' @('readme.txt')

		Test-CxxProjectFormatting $Repository -Config $Config | Should -BeTrue
	}

	It 'returns true for an empty repository' {
		Test-CxxProjectFormatting $Repository -Config $Config | Should -BeTrue
	}

	It 'ignores untracked sources' {
		Add-CommittedSource $Repository 'a.cpp' $Formatted
		$null = Add-GitTestFile $Repository 'untracked.cpp' $Unformatted

		Test-CxxProjectFormatting $Repository -Config $Config | Should -BeTrue
	}

	It 'checks staged but uncommitted sources' {
		Add-CommittedSource $Repository 'a.cpp' $Formatted
		$null = Add-GitTestFile $Repository 'staged.cpp' $Unformatted
		Invoke-Git $Repository add -- staged.cpp

		Test-CxxProjectFormatting $Repository -Config $Config 2>$null | Should -BeFalse
	}

	It 'checks the working tree content of tracked sources' {
		Add-CommittedSource $Repository 'a.cpp' $Formatted
		Set-Content -NoNewline -Path "$Repository/a.cpp" -Value $Unformatted

		Test-CxxProjectFormatting $Repository -Config $Config 2>$null | Should -BeFalse
	}

	It 'only checks sources below a subdirectory project path' {
		Add-CommittedSource $Repository 'project/a.cpp' $Formatted
		Add-CommittedSource $Repository 'other/b.cpp' $Unformatted

		Test-CxxProjectFormatting "$Repository/project" -Config $Config | Should -BeTrue
	}

	It 'handles source paths with spaces' {
		Add-CommittedSource $Repository 'with space/a file.cpp' $Formatted

		Test-CxxProjectFormatting $Repository -Config $Config | Should -BeTrue
	}

	It 'defaults to the current directory' {
		Add-CommittedSource $Repository 'a.cpp' $Unformatted

		Push-Location $Repository
		try
		{
			Test-CxxProjectFormatting -Config $Config 2>$null | Should -BeFalse
		}
		finally
		{
			Pop-Location
		}
	}

	It 'uses the given style' {
		Add-CommittedSource $Repository 'a.cpp' $OtherFormatted

		Test-CxxProjectFormatting $Repository -Config $OtherConfig | Should -BeTrue
		Test-CxxProjectFormatting $Repository -Config $Config 2>$null | Should -BeFalse
	}

	It 'ignores a .clang-format file in the project' {
		Copy-Item $OtherConfig "$Repository/.clang-format"
		Invoke-Git $Repository add -- .clang-format
		Add-CommittedSource $Repository 'a.cpp' $OtherFormatted

		Test-CxxProjectFormatting $Repository -Config $Config 2>$null | Should -BeFalse
	}

	It 'resolves a config path relative to the current directory' {
		Add-CommittedSource $Repository 'a.cpp' $Formatted

		Push-Location (Split-Path $Config)
		try
		{
			Test-CxxProjectFormatting $Repository -Config "./$(Split-Path -Leaf $Config)" | Should -BeTrue
		}
		finally
		{
			Pop-Location
		}
	}

	It 'throws when the config does not exist' {
		Add-CommittedSource $Repository 'a.cpp' $Formatted

		{ Test-CxxProjectFormatting $Repository -Config "$TestDrive/missing.clang-format" } | Should -Throw
	}

	Context 'without -Config' {
		BeforeAll {
			$DefaultFormatted = Format-Source $Unformatted $DefaultConfig
		}

		It 'accepts sources in the module style' {
			Add-CommittedSource $Repository 'a.cpp' $DefaultFormatted

			Test-CxxProjectFormatting $Repository | Should -BeTrue
		}

		It 'rejects unformatted sources' {
			Add-CommittedSource $Repository 'a.cpp' $Unformatted

			Test-CxxProjectFormatting $Repository 2>$null | Should -BeFalse
		}

		It 'rejects sources in another style' {
			$OtherStyle = @($Formatted, $OtherFormatted) | Where-Object { $_ -ne $DefaultFormatted } | Select-Object -First 1
			Add-CommittedSource $Repository 'a.cpp' $OtherStyle

			Test-CxxProjectFormatting $Repository 2>$null | Should -BeFalse
		}
	}
}
