BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force
	. "$PSScriptRoot/GitTestHelpers.ps1"

	$script:SavedEnvironment = Enter-GitTestEnvironment $TestDrive
}

AfterAll {
	Exit-GitTestEnvironment $script:SavedEnvironment
}

Describe 'Find-GitFiles' {
	BeforeEach {
		$Repository = New-GitTestRepository (Join-Path $TestDrive ([Guid]::NewGuid()))
	}

	BeforeAll {
		# The native path of a file in the repository, as Find-GitFiles returns it:
		function Get-RepositoryPath([string]$RelativePath)
		{
			return [IO.Path]::GetFullPath([IO.Path]::Join($Repository, $RelativePath))
		}
	}

	It 'finds matching tracked files at any depth' {
		$null = New-GitTestCommit $Repository 'files' @(
			'package_info.json'
			'a/package_info.json'
			'a/b/c/package_info.json'
			'a/other.json'
		)

		$Result = Find-GitFiles -Path $Repository -Pattern 'package_info.json'

		$Result | Sort-Object | Should -Be @(
			(Get-RepositoryPath "a/b/c/package_info.json")
			(Get-RepositoryPath "a/package_info.json")
			(Get-RepositoryPath "package_info.json")
		)
	}

	It 'supports glob patterns' {
		$null = New-GitTestCommit $Repository 'files' @('x.cpp', 'src/y.cpp', 'src/y.hpp', 'src/z.cppx')

		$Result = Find-GitFiles -Path $Repository -Pattern '*.cpp'

		$Result | Sort-Object | Should -Be @((Get-RepositoryPath "src/y.cpp"), (Get-RepositoryPath "x.cpp"))
	}

	It 'combines multiple patterns' {
		$null = New-GitTestCommit $Repository 'files' @('a.cpp', 'b/c.hpp', 'd.txt')

		$Result = Find-GitFiles -Path $Repository -Pattern '*.cpp', '*.hpp'

		$Result | Sort-Object | Should -Be @((Get-RepositoryPath "a.cpp"), (Get-RepositoryPath "b/c.hpp"))
	}

	It 'excludes untracked and ignored files' {
		$null = New-GitTestCommit $Repository 'files' @('tracked.txt', '.gitignore')
		Set-Content -Path (Get-RepositoryPath ".gitignore") -Value 'ignored.txt'
		Invoke-Git $Repository commit --quiet -am 'ignore'
		$null = Add-GitTestFile $Repository 'untracked.txt'
		$null = Add-GitTestFile $Repository 'ignored.txt'

		Find-GitFiles -Path $Repository -Pattern '*.txt' | Should -Be (Get-RepositoryPath "tracked.txt")
	}

	It 'includes staged but uncommitted files' {
		$null = Add-GitTestFile $Repository 'staged.txt'
		Invoke-Git $Repository add -- staged.txt

		Find-GitFiles -Path $Repository -Pattern '*.txt' | Should -Be (Get-RepositoryPath "staged.txt")
	}

	It 'only searches below a subdirectory path' {
		$null = New-GitTestCommit $Repository 'files' @('top.txt', 'sub/inner.txt', 'sub/deep/deeper.txt', 'other/x.txt')

		$Result = Find-GitFiles -Path (Get-RepositoryPath "sub") -Pattern '*.txt'

		$Result | Sort-Object | Should -Be @((Get-RepositoryPath "sub/deep/deeper.txt"), (Get-RepositoryPath "sub/inner.txt"))
	}

	It 'defaults to the current directory' {
		$null = New-GitTestCommit $Repository 'files' @('a.txt')

		Push-Location $Repository
		try
		{
			Find-GitFiles -Pattern '*.txt' | Should -Be (Get-RepositoryPath "a.txt")
		}
		finally
		{
			Pop-Location
		}
	}

	It 'handles file names with spaces and special characters' {
		$null = New-GitTestCommit $Repository 'files' @("with space/file name.txt", "quote'd.txt", 'ünïcödé.txt')

		$Result = Find-GitFiles -Path $Repository -Pattern '*.txt'

		$Result | Sort-Object | Should -Be (@(
			(Get-RepositoryPath "quote'd.txt")
			(Get-RepositoryPath "with space/file name.txt")
			(Get-RepositoryPath "ünïcödé.txt")
		) | Sort-Object)
	}

	It 'returns nothing when no files match' {
		$null = New-GitTestCommit $Repository 'files' @('a.txt')

		@(Find-GitFiles -Path $Repository -Pattern '*.json').Count | Should -Be 0
	}

	It 'fails outside of a git repository' {
		$NotRepository = Join-Path $TestDrive ([Guid]::NewGuid())
		$null = New-Item -ItemType Directory $NotRepository

		# Stop git from discovering a repository above TestDrive:
		$env:GIT_CEILING_DIRECTORIES = $TestDrive
		try
		{
			{ Find-GitFiles -Path $NotRepository -Pattern '*' } | Should -Throw
		}
		finally
		{
			$env:GIT_CEILING_DIRECTORIES = $null
		}
	}
}
