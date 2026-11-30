BeforeDiscovery {
	$SkipPython = !(Get-Command python -CommandType Application -ErrorAction Ignore)
}

BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force
	. "$PSScriptRoot/GitTestHelpers.ps1"

	$script:SavedEnvironment = Enter-GitTestEnvironment $TestDrive

	function Set-PackageInfo([string]$Directory, [hashtable]$PackageInfo)
	{
		$null = New-Item -ItemType Directory -Path $Directory -Force
		$PackageInfo | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $Directory 'package_info.json')
	}

	# Reads the entries of a .tar.gz archive, keyed by name.
	function Read-PackageArchive([string]$Path)
	{
		$Entries = [ordered]@{}

		$File = [IO.File]::OpenRead($Path)
		try
		{
			$GZip = [IO.Compression.GZipStream]::new($File, [IO.Compression.CompressionMode]::Decompress)
			$Reader = [Formats.Tar.TarReader]::new($GZip)

			while ($Entry = $Reader.GetNextEntry())
			{
				$Content = ''
				if ($Entry.DataStream)
				{
					$Content = [IO.StreamReader]::new($Entry.DataStream).ReadToEnd()
				}

				$Entries[$Entry.Name] = [PSCustomObject]@{
					Mode = [int]$Entry.Mode
					Content = $Content
				}
			}
		}
		finally
		{
			$File.Dispose()
		}

		return $Entries
	}

	function Read-ArchivedPackageInfo([string]$Path)
	{
		return (Read-PackageArchive $Path)['package_info.json'].Content | ConvertFrom-Json -AsHashtable
	}
}

AfterAll {
	Exit-GitTestEnvironment $script:SavedEnvironment
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'New-PackageArchive' -Skip:$SkipPython {
	BeforeEach {
		$Repository = New-GitTestRepository (Join-Path $TestDrive ([Guid]::NewGuid()))
		$Archive = Join-Path $TestDrive "$([Guid]::NewGuid()).tar.gz"

		$PackageInfo = @{ package = 'test'; version = '1.0.0'; package_type = 'static-library' }
	}

	It 'archives the tracked files' {
		Set-PackageInfo $Repository $PackageInfo
		$null = New-GitTestCommit $Repository 'files' @('conanfile.py', 'include/test.hpp', 'source/test.cpp')
		Invoke-Git $Repository add -- package_info.json
		Invoke-Git $Repository commit --quiet -m 'package info'

		$null = Add-GitTestFile $Repository 'untracked.txt'
		$null = Add-GitTestFile $Repository 'staged.txt'
		Invoke-Git $Repository add -- staged.txt

		New-PackageArchive $Repository -ArchivePath $Archive

		$Entries = Read-PackageArchive $Archive
		@($Entries.Keys) | Sort-Object | Should -Be @(
			'conanfile.py'
			'include/test.hpp'
			'package_info.json'
			'source/test.cpp'
		)
		$Entries['source/test.cpp'].Content | Should -Be "files$([Environment]::NewLine)"
	}

	It 'preserves the executable bit' {
		Set-PackageInfo $Repository $PackageInfo
		Invoke-Git $Repository add -- package_info.json
		$null = New-GitTestCommit $Repository 'files' @('plain.txt', 'script.sh')
		Invoke-Git $Repository update-index --chmod=+x -- script.sh
		Invoke-Git $Repository commit --quiet -m 'executable'

		New-PackageArchive $Repository -ArchivePath $Archive

		$Entries = Read-PackageArchive $Archive
		$Entries['script.sh'].Mode | Should -Be 0x1ED # 0o755
		$Entries['plain.txt'].Mode | Should -Be 0x1A4 # 0o644
	}

	It 'writes the package info unchanged without inheritance' {
		Set-PackageInfo $Repository $PackageInfo
		Invoke-Git $Repository add -- package_info.json
		Invoke-Git $Repository commit --quiet -m 'package info'

		New-PackageArchive $Repository -ArchivePath $Archive

		$Result = Read-ArchivedPackageInfo $Archive
		$Result.Keys | Sort-Object | Should -Be @('package', 'package_type', 'version')
		$Result.package | Should -Be 'test'
		$Result.version | Should -Be '1.0.0'
		$Result.package_type | Should -Be 'static-library'
	}

	It 'archives a package in a subdirectory with the merged package info' {
		Set-PackageInfo $Repository @{
			authors = 'Parent'
			license = 'MIT'
			requirements = @(@{ package = 'parent-dependency'; version = '1.0' })
		}
		Set-PackageInfo "$Repository/packages/test" @{
			inherit = $true
			package = 'test'
			license = 'BSL-1.0'
			requirements = @(@{ package = 'child-dependency'; version = '2.0' })
		}
		$null = New-GitTestCommit $Repository 'files' @('outside.txt', 'packages/test/conanfile.py')
		Invoke-Git $Repository add -- package_info.json packages/test/package_info.json
		Invoke-Git $Repository commit --quiet -m 'package info'

		New-PackageArchive "$Repository/packages/test" -ArchivePath $Archive

		@((Read-PackageArchive $Archive).Keys) | Sort-Object | Should -Be @('conanfile.py', 'package_info.json')

		$Result = Read-ArchivedPackageInfo $Archive
		$Result.Keys | Should -Not -Contain 'inherit'
		$Result.package | Should -Be 'test'
		$Result.authors | Should -Be 'Parent'
		$Result.license | Should -Be 'BSL-1.0'
		$Result.requirements.package | Should -Be @('parent-dependency', 'child-dependency')
	}

	It 'defaults to the current directory' {
		Set-PackageInfo $Repository $PackageInfo
		Invoke-Git $Repository add -- package_info.json
		$null = New-GitTestCommit $Repository 'files' @('conanfile.py')

		Push-Location $Repository
		try
		{
			New-PackageArchive -ArchivePath $Archive
		}
		finally
		{
			Pop-Location
		}

		@((Read-PackageArchive $Archive).Keys) | Sort-Object | Should -Be @('conanfile.py', 'package_info.json')
	}

	It 'fails without a package info' {
		$null = New-GitTestCommit $Repository 'files' @('conanfile.py')

		{ New-PackageArchive $Repository -ArchivePath $Archive 2>$null } | Should -Throw -ExceptionType ([Management.Automation.NativeCommandExitException])
	}

	It 'fails on an invalid package info' {
		Set-PackageInfo $Repository @{ package_type = 'unknown' }
		Invoke-Git $Repository add -- package_info.json
		$null = New-GitTestCommit $Repository 'files'

		{ New-PackageArchive $Repository -ArchivePath $Archive 2>$null } | Should -Throw -ExceptionType ([Management.Automation.NativeCommandExitException])
	}

	Context 'with an existing archive' {
		BeforeEach {
			Set-PackageInfo $Repository $PackageInfo
			Invoke-Git $Repository add -- package_info.json
			Invoke-Git $Repository commit --quiet -m 'package info'

			Set-Content -Path $Archive -Value 'existing'
		}

		It 'refuses to overwrite it' {
			{ New-PackageArchive $Repository -ArchivePath $Archive 2>$null } | Should -Throw -ExceptionType ([Management.Automation.NativeCommandExitException])
			Get-Content -Raw $Archive | Should -Be "existing$([Environment]::NewLine)"
		}

		It 'overwrites it with -Force' {
			New-PackageArchive $Repository -ArchivePath $Archive -Force

			(Read-ArchivedPackageInfo $Archive).package | Should -Be 'test'
		}
	}
}
