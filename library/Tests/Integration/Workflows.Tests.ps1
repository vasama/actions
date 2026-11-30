BeforeDiscovery {
	. "$PSScriptRoot/Common.ps1"
	. "$TestsRoot/ClangFormat.ps1"
	$SkipAll = !(Test-IntegrationPlatform)
	$SkipClang = !(Test-IntegrationCompiler clang)
	$SkipBranchTest = $SkipAll -or !(Test-IntegrationCompiler $IntegrationDefaultCompiler) -or
		!(Test-IntegrationTool git) -or !(Test-ClangFormat)
	$SkipCoverage = $SkipClang -or !(Test-IntegrationTool llvm-profdata, llvm-cov)
	$SkipAnalysis = $SkipClang -or !(Test-IntegrationTool clang-tidy)
	$SkipFuzzing = $SkipClang

	# Each platform's compilers, with the default build system (Visual Studio on Windows):
	$TestingCases = if ($IsWindows)
	{
		@{ Compiler = 'msvc'; Configuration = 'Debug'; Sanitizers = @(); Preset = 'vsm-msvc-debug' }
		@{ Compiler = 'msvc'; Configuration = 'Release'; Sanitizers = @(); Preset = 'vsm-msvc-release' }
		@{ Compiler = 'msvc'; Configuration = 'Debug'; Sanitizers = @('asan'); Preset = 'vsm-msvc-asan-debug' }
		@{ Compiler = 'clang-cl'; Configuration = 'Debug'; Sanitizers = @(); Preset = 'vsm-clang-cl-debug' }
	}
	else
	{
		@{ Compiler = 'gcc'; Configuration = 'Debug'; Sanitizers = @(); Preset = 'vsm-gcc-debug' }
		@{ Compiler = 'gcc'; Configuration = 'Release'; Sanitizers = @(); Preset = 'vsm-gcc-release' }
		@{ Compiler = 'gcc'; Configuration = 'Debug'; Sanitizers = @('asan'); Preset = 'vsm-gcc-asan-debug' }
		@{ Compiler = 'clang'; Configuration = 'Debug'; Sanitizers = @(); Preset = 'vsm-clang-debug' }
		@{ Compiler = 'clang'; Configuration = 'Debug'; Sanitizers = @('asan', 'ubsan'); Preset = 'vsm-clang-asan-ubsan-debug' }
	}
}

BeforeAll {
	. "$PSScriptRoot/Common.ps1"
	Import-Module $IntegrationModule -Force

	$SavedConanHome = $env:CONAN_HOME
	$SavedAsanOptions = $env:ASAN_OPTIONS

	# The tests do not read the stack traces, and symbolizing one can take seconds
	# when the symbolizer fetches debug info for system libraries, e.g. through debuginfod.
	$env:ASAN_OPTIONS = 'symbolize=0'

	$WorkDirectory = New-IntegrationDirectory
	$ConanHome = Initialize-TestConanHome "$WorkDirectory/conan"

	$ProjectCount = 0
	function New-ProjectCopy
	{
		Copy-TestProject "$WorkDirectory/project-$((++$script:ProjectCount))"
	}
}

AfterAll {
	$env:CONAN_HOME = $SavedConanHome
	$env:ASAN_OPTIONS = $SavedAsanOptions
	Remove-Item -Recurse -Force $WorkDirectory -ErrorAction Ignore
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'Invoke-CxxTestingWorkflow' -Tag Integration -Skip:$SkipAll {
	It 'builds and tests with <Compiler> <Configuration> <Sanitizers>' -ForEach $TestingCases {
		if (!(Test-IntegrationCompiler $Compiler))
		{
			Set-ItResult -Skipped -Because "$Compiler is not installed"
			return
		}

		$ProjectPath = New-ProjectCopy

		Invoke-CxxTestingWorkflow $ProjectPath `
			-Compiler $Compiler `
			-Configuration $Configuration `
			-Sanitizers $Sanitizers `
			-ConanBuild missing

		$BuildDirectory = [IO.Path]::Join($ProjectPath, 'build', $Preset)
		Get-TestExecutablePath $BuildDirectory test_project_tests $Configuration $IntegrationDefaultBuildSystem |
			Should -Exist
	}

	It 'fails when a dependency binary is missing' {
		$ProjectPath = New-ProjectCopy

		# No other test builds arith in these configurations:
		$Arguments = $IsWindows ?
			@{ Compiler = 'clang-cl'; Configuration = 'Release' } :
			@{ Compiler = 'gcc'; Sanitizers = 'ubsan' }

		{ Invoke-CxxTestingWorkflow $ProjectPath @Arguments } | Should -Throw
	}
}

Describe 'Invoke-CxxBranchTestWorkflow' -Tag Integration -Skip:$SkipBranchTest {
	BeforeAll {
		. "$TestsRoot/Unit/Public/GitTestHelpers.ps1"
		$SavedGitEnvironment = Enter-GitTestEnvironment $TestDrive
		$SavedSetupScript = $env:VSM_CXX_PROJECT_SETUP

		$DefaultStyle = Convert-Path "$(Split-Path $IntegrationModule)/Data/clang-format.yaml"

		# The branch test builds with the default compiler and build system:
		function Get-BranchTestExecutable([string]$ProjectPath, [string]$Configuration)
		{
			$BuildDirectory = [IO.Path]::Join(
				$ProjectPath, 'build', "vsm-$IntegrationDefaultCompiler-$($Configuration.ToLowerInvariant())")

			return Get-TestExecutablePath $BuildDirectory test_project_tests $Configuration $IntegrationDefaultBuildSystem
		}

		# Compiler errors in the source file, and any compiler error, as GCC or MSVC through MSBuild report them:
		$SourceErrorPattern = $IsWindows ? 'test_project\.cpp\(\d+(,\d+)?\): error C\d+:' : 'test_project\.cpp:\d+:\d+: error:'
		$AnyErrorPattern = $IsWindows ? ': error C\d+:' : ': error:'

		# Records the commit that each test run starts on:
		$SetupScript = "$TestDrive/setup.ps1"
		$SetupLog = "$TestDrive/setup.log"
		Set-Content -Path $SetupScript -Value "git rev-parse HEAD | Add-Content -Path '$SetupLog'"

		# Formats source with the module style, so that it passes the lint:
		function Format-Source([string]$Source)
		{
			$Output = $Source | clang-format --style=file:$DefaultStyle --assume-filename=file.cpp
			if ($LastExitCode -ne 0) { throw 'clang-format failed' }
			return ($Output -join "`n") + "`n"
		}

		# A repository holding the test project, with the project on the base branch
		# and a feature branch of the given commits. Each commit replaces files.
		function New-ProjectRepository([hashtable[]]$Commits)
		{
			$Repository = New-ProjectCopy
			Set-Content -Path "$Repository/.gitignore" -Value 'build/', 'CMakeUserPresets.json'
			$null = New-GitTestRepository $Repository
			Invoke-Git $Repository add --all
			Invoke-Git $Repository commit --quiet -m 'project'
			Invoke-Git $Repository switch --quiet -c feature

			$Hashes = foreach ($Commit in $Commits)
			{
				foreach ($File in $Commit.Files.Keys)
				{
					Set-Content -NoNewline -Path "$Repository/$File" -Value $Commit.Files[$File]
					Invoke-Git $Repository add -- $File
				}
				Invoke-Git $Repository commit --quiet --allow-empty -m $Commit.Message
				Invoke-Git $Repository rev-parse HEAD
			}

			return @{ Path = $Repository; Commits = @($Hashes) }
		}

		function Read-SetupLog
		{
			return @(Get-Content $SetupLog -ErrorAction Ignore)
		}

		# Runs a branch test that is expected to fail and returns its output.
		function Invoke-FailingBranchTest([hashtable]$Parameters)
		{
			$Output = [Collections.Generic.List[object]]::new()
			$Failed = $false
			try
			{
				Invoke-CxxBranchTestWorkflow @Parameters *>&1 | ForEach-Object { $Output.Add($_) }
			}
			catch
			{
				$Failed = $true
			}
			$Failed | Should -BeTrue -Because 'the branch test should fail'
			return ($Output | Out-String)
		}

		$BrokenSource = Format-Source 'int test_project::sum_of_squares(int const a, int const b) { return a +; }'
		$WorkingSource = Get-Content -Raw "$IntegrationData/TestProject/source/test_project.cpp"
		$FailingTest = Format-Source 'int main() { return 1; }'
		$UnformattedTest = 'int  main( ){return 0;}'
	}

	BeforeEach {
		$env:VSM_CXX_PROJECT_SETUP = $SetupScript
		Remove-Item $SetupLog -ErrorAction Ignore
	}

	AfterAll {
		$env:VSM_CXX_PROJECT_SETUP = $SavedSetupScript
		Exit-GitTestEnvironment $SavedGitEnvironment
	}

	It 'lints, then builds and tests every commit in Release' {
		$Project = New-ProjectRepository @(
			@{ Message = 'first' }
			@{ Message = 'second'; Files = @{ 'readme.txt' = 'second' } }
		)

		Invoke-CxxBranchTestWorkflow $Project.Path

		Read-SetupLog | Should -Be $Project.Commits
		Get-BranchTestExecutable $Project.Path Release | Should -Exist
		Invoke-Git $Project.Path branch --show-current | Should -Be 'feature'
		Invoke-Git $Project.Path rev-parse HEAD | Should -Be $Project.Commits[-1]
		Test-Path "$($Project.Path)/.git/rebase-merge" | Should -BeFalse
	}

	It 'lints every commit before testing any' {
		$Project = New-ProjectRepository @(
			@{ Message = 'good' }
			@{ Message = 'unformatted'; Files = @{ 'test/main.cpp' = $UnformattedTest } }
		)

		$Output = Invoke-FailingBranchTest @{ ProjectPath = $Project.Path }

		$Output | Should -Match 'main\.cpp:\d+:\d+: error: code should be clang-formatted'
		Read-SetupLog | Should -BeNullOrEmpty
		[IO.Path]::Join($Project.Path, 'build') | Should -Not -Exist
		Invoke-Git $Project.Path rev-parse HEAD | Should -Be $Project.Commits[1]
	}

	It 'lints with the style of -ClangFormatConfig' {
		$Style = "$TestDrive/gnu.clang-format"
		Set-Content -Path $Style -Value 'BasedOnStyle: GNU'
		$Project = New-ProjectRepository @(@{ Message = 'only' })

		$Output = Invoke-FailingBranchTest @{ ProjectPath = $Project.Path; ClangFormatConfig = $Style }

		$Output | Should -Match 'error: code should be clang-formatted'
		Read-SetupLog | Should -BeNullOrEmpty
	}

	It 'only tests the commits after -BaseRef' {
		$Project = New-ProjectRepository @(
			@{ Message = 'broken'; Files = @{ 'source/test_project.cpp' = $BrokenSource } }
			@{ Message = 'fixed'; Files = @{ 'source/test_project.cpp' = $WorkingSource } }
		)

		Invoke-CxxBranchTestWorkflow $Project.Path -BaseRef $Project.Commits[0]

		Read-SetupLog | Should -Be $Project.Commits[1]
	}

	It 'builds the configuration given by -Config' {
		$Project = New-ProjectRepository @(@{ Message = 'only' })

		Invoke-CxxBranchTestWorkflow $Project.Path -Config Debug

		Get-BranchTestExecutable $Project.Path Debug | Should -Exist
		[IO.Path]::Join($Project.Path, 'build', "vsm-$IntegrationDefaultCompiler-release") | Should -Not -Exist
	}

	It 'fails and stops at a commit that does not build' {
		$Project = New-ProjectRepository @(
			@{ Message = 'good' }
			@{ Message = 'broken'; Files = @{ 'source/test_project.cpp' = $BrokenSource } }
			@{ Message = 'fixed'; Files = @{ 'source/test_project.cpp' = $WorkingSource } }
		)

		$Output = Invoke-FailingBranchTest @{ ProjectPath = $Project.Path }

		$Output | Should -Match $SourceErrorPattern
		$Output | Should -Not -Match 'clang-formatted'
		Read-SetupLog | Should -Be $Project.Commits[0..1]
		Invoke-Git $Project.Path rev-parse HEAD | Should -Be $Project.Commits[1]
		Test-Path "$($Project.Path)/.git/rebase-merge" | Should -BeTrue
	}

	It 'fails and stops at a commit whose tests fail' {
		$Project = New-ProjectRepository @(
			@{ Message = 'failing'; Files = @{ 'test/main.cpp' = $FailingTest } }
			@{ Message = 'after' }
		)

		$Output = Invoke-FailingBranchTest @{ ProjectPath = $Project.Path }

		$Output | Should -Match 'tests failed'
		$Output | Should -Not -Match $AnyErrorPattern
		Read-SetupLog | Should -Be $Project.Commits[0]
		Invoke-Git $Project.Path rev-parse HEAD | Should -Be $Project.Commits[0]
	}

	It 'runs without a setup script' {
		$env:VSM_CXX_PROJECT_SETUP = $null
		$Project = New-ProjectRepository @(@{ Message = 'only' })

		Invoke-CxxBranchTestWorkflow $Project.Path

		$SetupLog | Should -Not -Exist
		Invoke-Git $Project.Path rev-parse HEAD | Should -Be $Project.Commits[0]
	}
}

# Coverage, clang-tidy and fuzzing use Clang with Ninja, which the module only supports on Linux.
Describe 'Invoke-CxxCoverageWorkflow' -Tag Integration, Linux -Skip:$SkipCoverage {
	BeforeAll {
		$ProjectPath = New-ProjectCopy
		$Html = "$TestDrive/coverage-html"
		$Json = "$TestDrive/coverage.json"
		$Summary = "$TestDrive/coverage.txt"

		Invoke-CxxCoverageWorkflow $ProjectPath -Html $Html -Json $Json -Summary $Summary -ConanBuild missing

		$Files = (Get-Content -Raw $Json | ConvertFrom-Json).data.files
		$Library = [IO.Path]::Join($ProjectPath, 'source', 'test_project.cpp')
	}

	It 'covers the project sources' {
		$Files.filename | Should -Contain $Library
	}

	It 'measures the lines that the tests ran' {
		$File = $Files | Where-Object filename -eq $Library
		$File.summary.lines.count | Should -BeGreaterThan 0
		$File.summary.lines.percent | Should -Be 100
	}

	It 'excludes the test code' {
		$Files.filename | Should -Not -Contain ([IO.Path]::Join($ProjectPath, 'test', 'main.cpp'))
	}

	It 'excludes the dependencies' {
		$Files.filename | Where-Object { $_ -like '*arith*' } | Should -BeNullOrEmpty
	}

	It 'writes the summary' {
		Get-Content -Raw $Summary | Should -Match 'test_project\.cpp'
	}

	It 'writes the HTML report' {
		"$Html/index.html" | Should -Exist
	}
}

Describe 'Invoke-CxxAnalysisWorkflow clang tidy' -Tag Integration, Linux -Skip:$SkipAnalysis {
	It 'succeeds on clean code' {
		$ProjectPath = New-ProjectCopy
		$Output = "$TestDrive/clean.txt"

		Invoke-CxxAnalysisWorkflow tidy $ProjectPath -Compiler clang -Output $Output -ConanBuild missing |
			Should -BeTrue

		(Get-Content -Raw $Output).Trim() | Should -BeNullOrEmpty
	}

	It 'reports a diagnostic' {
		$ProjectPath = New-ProjectCopy
		$Output = "$TestDrive/diagnostic.txt"

		Add-Content "$ProjectPath/source/test_project.cpp" @(
			''
			'int* null_pointer();'
			'int* null_pointer() { return 0; }'
		)

		Invoke-CxxAnalysisWorkflow tidy $ProjectPath -Compiler clang -Output $Output -PrintCommands -ConanBuild missing |
			Should -BeFalse

		$Content = Get-Content -Raw $Output
		$Content | Should -Match 'modernize-use-nullptr'
		$Content | Should -Match 'clang-tidy --config-file'
	}
}

Describe 'Invoke-CxxFuzzingWorkflow' -Tag Integration, Linux -Skip:$SkipFuzzing {
	BeforeAll {
		$FuzzingPreset = 'vsm-clang-asan-ubsan-fuzzing-debug'

		function Invoke-Fuzzing([string]$ProjectPath, [hashtable]$Options = @{})
		{
			Invoke-CxxFuzzingWorkflow $ProjectPath `
				-Compiler clang `
				-Sanitizers asan, ubsan `
				-TotalTimeLimit 2 `
				-Parallelism 1 `
				-ConanBuild missing `
				@Options
		}
	}

	Context 'on a target that does not crash' {
		BeforeAll {
			$ProjectPath = New-ProjectCopy
			$CorpusOutput = "$TestDrive/corpus"
			$Output = "$TestDrive/output"

			# An existing corpus, which the workflow reads but does not write to:
			$MergedCorpus = (New-Item -ItemType Directory "$TestDrive/merged").FullName
			Set-Content -NoNewline -Path "$MergedCorpus/seed" -Value 'seed'

			$Result = Invoke-Fuzzing $ProjectPath @{
				MergedCorpusDirectory = $MergedCorpus
				CorpusOutputDirectory = $CorpusOutput
				OutputDirectory = $Output
			}

			$Log = Get-Content -Raw "$Output/test_project_fuzz.log"
			$Corpus = @(Get-ChildItem -File "$CorpusOutput/test_project_fuzz")
		}

		It 'succeeds' {
			$Result | Should -BeOfType [bool]
			$Result | Should -BeTrue
		}

		It 'builds the fuzz target in the fuzzing preset' {
			[IO.Path]::Join($ProjectPath, 'build', $FuzzingPreset, 'test_project_fuzz') | Should -Exist
		}

		It 'runs the target with libFuzzer until the time limit' {
			$Log | Should -Match 'Done \d+ runs in \d+ second'
			$Log | Should -Match 'stat::number_of_executed_units: *[1-9]'
		}

		It 'writes new inputs to the corpus directory of the target' {
			$Corpus.Count | Should -BeGreaterThan 0
		}

		It 'reads the merged corpus' {
			$Log | Should -Match "1 files found in $([regex]::Escape($MergedCorpus))"
			@(Get-ChildItem -Name $MergedCorpus) -join ', ' | Should -Be 'seed'
		}

		It 'passes the libFuzzer flags of the CTest command' {
			$Log | Should -Not -Match '-max_len is not provided'
			$Corpus.Length | Should -Not -BeGreaterThan 8
		}

		It 'writes no crash input' {
			"$Output/test_project_fuzz.dat" | Should -Not -Exist
		}
	}

	Context 'on a target that crashes' {
		BeforeAll {
			$ProjectPath = New-ProjectCopy
			Set-Content "$ProjectPath/fuzz/fuzz.cpp" @(
				'#include <cstddef>'
				'#include <cstdint>'
				'#include <cstdlib>'
				''
				'extern "C" int LLVMFuzzerTestOneInput(uint8_t const* const data, size_t const size)'
				'{'
				'	if (size >= 1 && data[0] == 0x78) std::abort();'
				'	return 0;'
				'}'
			)

			# Without output directories, the workflow writes to the current directory:
			$WorkingDirectory = (New-Item -ItemType Directory "$TestDrive/crash").FullName
			Push-Location $WorkingDirectory
			try
			{
				$Result = Invoke-Fuzzing $ProjectPath
			}
			finally
			{
				Pop-Location
			}

			$Output = "$WorkingDirectory/fuzzing/output"
		}

		It 'fails' {
			$Result | Should -BeOfType [bool]
			$Result | Should -BeFalse
		}

		It 'writes the crashing input' {
			$Artifact = "$Output/test_project_fuzz.dat"
			$Artifact | Should -Exist
			[IO.File]::ReadAllBytes($Artifact)[0] | Should -Be 0x78
		}

		It 'writes the crash to the log' {
			Get-Content -Raw "$Output/test_project_fuzz.log" | Should -Match 'deadly signal'
		}

		It 'creates the default corpus directory' {
			"$WorkingDirectory/fuzzing/corpus/test_project_fuzz" | Should -Exist
		}
	}
}
