BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force
}

AfterAll {
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

# $IsWindows/$IsLinux/$IsMacOS are read-only, so each platform's branch is
# only covered when the tests run on that platform.

Describe 'Get-PlatformDefaultCompiler' {
	It 'returns msvc on Windows' -Skip:(!$IsWindows) {
		InModuleScope Vasama.Actions { Get-PlatformDefaultCompiler } | Should -Be 'msvc'
	}

	It 'returns gcc on Linux' -Skip:(!$IsLinux) {
		InModuleScope Vasama.Actions { Get-PlatformDefaultCompiler } | Should -Be 'gcc'
	}

	It 'returns clang on macOS' -Skip:(!$IsMacOS) {
		InModuleScope Vasama.Actions { Get-PlatformDefaultCompiler } | Should -Be 'clang'
	}
}

Describe 'Get-PlatformDefaultBuildSystem' {
	It 'returns ninja for <_>' -ForEach @('gcc', 'clang') {
		InModuleScope Vasama.Actions -Parameters @{ Compiler = $_ } {
			Get-PlatformDefaultBuildSystem $Compiler
		} | Should -Be 'ninja'
	}

	It 'returns visual-studio for <_> on Windows' -ForEach @('msvc', 'clang-cl') -Skip:(!$IsWindows) {
		InModuleScope Vasama.Actions -Parameters @{ Compiler = $_ } {
			Get-PlatformDefaultBuildSystem $Compiler
		} | Should -Be 'visual-studio'
	}

	It 'returns ninja for <_> outside Windows' -ForEach @('msvc', 'clang-cl') -Skip:$IsWindows {
		InModuleScope Vasama.Actions -Parameters @{ Compiler = $_ } {
			Get-PlatformDefaultBuildSystem $Compiler
		} | Should -Be 'ninja'
	}
}
