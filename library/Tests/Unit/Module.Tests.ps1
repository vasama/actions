BeforeDiscovery {
	$PublicFunctions = @(Get-ChildItem "$ModuleRoot/Public" -Filter *.ps1 -Recurse | ForEach-Object BaseName)
}

BeforeAll {
	$ModuleManifest = "$ModuleRoot/Vasama.Actions.psd1"
	$Module = Import-Module $ModuleManifest -Force -PassThru
}

AfterAll {
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'Module manifest' {
	It 'is valid' {
		{ Test-ModuleManifest $ModuleManifest } | Should -Not -Throw
	}

	It 'exports no functions that have no source file' {
		$Sources = @(Get-ChildItem "$ModuleRoot/Public" -Filter *.ps1 -Recurse | ForEach-Object BaseName)
		$Module.ExportedFunctions.Keys | Where-Object { $_ -notin $Sources } | Should -BeNullOrEmpty
	}
}

Describe 'Public function <_>' -ForEach $PublicFunctions {
	It 'is exported' {
		$Module.ExportedFunctions.Keys | Should -Contain $_
	}
}
