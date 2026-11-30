BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force
}

AfterAll {
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'Invoke-WithWorkingDirectory' {
	BeforeEach {
		$Directory = New-Item -ItemType Directory -Path "$TestDrive/work" -Force
		$Original = (Get-Location).Path
	}

	It 'runs the action in the given directory' {
		$Location = InModuleScope Vasama.Actions -Parameters @{ Directory = $Directory.FullName } {
			Invoke-WithWorkingDirectory $Directory { (Get-Location).Path }
		}

		$Location | Should -Be $Directory.FullName
	}

	It 'returns the output of the action' {
		InModuleScope Vasama.Actions -Parameters @{ Directory = $Directory.FullName } {
			Invoke-WithWorkingDirectory $Directory { 1; 2 }
		} | Should -Be @(1, 2)
	}

	It 'restores the location when the action throws' {
		{
			InModuleScope Vasama.Actions -Parameters @{ Directory = $Directory.FullName } {
				Invoke-WithWorkingDirectory $Directory { throw 'boom' }
			}
		} | Should -Throw 'boom'

		(Get-Location).Path | Should -Be $Original
	}

	It 'throws when the path does not exist' {
		{
			InModuleScope Vasama.Actions -Parameters @{ Path = "$TestDrive/missing" } {
				Invoke-WithWorkingDirectory $Path { }
			}
		} | Should -Throw
	}

	It 'throws when the path is a file' {
		$File = New-Item -ItemType File -Path "$TestDrive/file" -Force

		{
			InModuleScope Vasama.Actions -Parameters @{ Path = $File.FullName } {
				Invoke-WithWorkingDirectory $Path { }
			}
		} | Should -Throw 'Path not found*'
	}
}
