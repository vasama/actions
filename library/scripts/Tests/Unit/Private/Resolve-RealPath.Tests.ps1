BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force

	function Resolve-RealPathInModule([string]$Path, [int]$MaxSymbolicLinks = 40)
	{
		InModuleScope Vasama.Actions -Parameters @{ Path = $Path; Max = $MaxSymbolicLinks } {
			Resolve-RealPath -Path $Path -MaxSymbolicLinks $Max
		}
	}
}

AfterAll {
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

# Creating symbolic links on Windows needs elevation or developer mode.
Describe 'Resolve-RealPath' -Skip:$IsWindows {
	BeforeAll {
		# TestDrive itself may live under a symbolic link (e.g. /tmp on macOS).
		$Root = & realpath $TestDrive

		New-Item -ItemType Directory -Path "$Root/real/nested" -Force | Out-Null
		New-Item -ItemType File -Path "$Root/real/nested/file" -Force | Out-Null

		New-Item -ItemType SymbolicLink -Path "$Root/absolute" -Target "$Root/real" | Out-Null
		New-Item -ItemType SymbolicLink -Path "$Root/relative" -Target 'real/nested' | Out-Null
		New-Item -ItemType SymbolicLink -Path "$Root/chain" -Target 'absolute' | Out-Null
		New-Item -ItemType SymbolicLink -Path "$Root/loop-a" -Target 'loop-b' | Out-Null
		New-Item -ItemType SymbolicLink -Path "$Root/loop-b" -Target 'loop-a' | Out-Null
	}

	It 'returns a path without links unchanged' {
		Resolve-RealPathInModule "$Root/real/nested/file" | Should -Be "$Root/real/nested/file"
	}

	It 'resolves an absolute link target' {
		Resolve-RealPathInModule "$Root/absolute/nested" | Should -Be "$Root/real/nested"
	}

	It 'resolves a relative link target against the link''s directory' {
		Resolve-RealPathInModule "$Root/relative/file" | Should -Be "$Root/real/nested/file"
	}

	It 'resolves a chain of links' {
		Resolve-RealPathInModule "$Root/chain/nested/file" | Should -Be "$Root/real/nested/file"
	}

	It 'resolves .. against the physical parent of a link' {
		# Lexically this would be $Root, but 'relative' is really real/nested.
		Resolve-RealPathInModule "$Root/relative/.." | Should -Be "$Root/real"
	}

	It 'ignores . components' {
		Resolve-RealPathInModule "$Root/./real/./nested" | Should -Be "$Root/real/nested"
	}

	It 'resolves a relative path against the current location' {
		Push-Location $Root
		try
		{
			Resolve-RealPathInModule 'relative/file' | Should -Be "$Root/real/nested/file"
		}
		finally
		{
			Pop-Location
		}
	}

	It 'accepts paths from the pipeline' {
		InModuleScope Vasama.Actions -Parameters @{ Root = $Root } {
			"$Root/absolute", "$Root/relative" | Resolve-RealPath
		} | Should -Be @("$Root/real", "$Root/real/nested")
	}

	It 'agrees with realpath(1)' {
		Resolve-RealPathInModule "$Root/chain/nested/../nested/file" |
			Should -Be (& realpath "$Root/chain/nested/../nested/file")
	}

	It 'throws on a link loop' {
		{ Resolve-RealPathInModule "$Root/loop-a" } | Should -Throw 'Too many levels of symbolic links*'
	}

	It 'throws when the link limit is exceeded' {
		{ Resolve-RealPathInModule "$Root/chain" -MaxSymbolicLinks 1 } | Should -Throw 'Too many levels of symbolic links*'
	}

	It 'throws when a component does not exist' {
		{ Resolve-RealPathInModule "$Root/real/missing" } | Should -Throw
	}
}
