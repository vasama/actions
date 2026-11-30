BeforeAll {
	Import-Module "$ModuleRoot/Vasama.Actions.psd1" -Force

	$DataRoot = "$TestsRoot/Unit/Data/Coverage"

	# Coverage data for a single file, in the shape of `llvm-cov export --format=text`.
	# Segment: [line, column, count, hasCount, isRegionEntry, isGapRegion]
	# Branch: [l1, c1, l2, c2, trueCount, falseCount, fileId, expandedFileId, kind]
	function New-Coverage([string]$File, [object[]]$Segments = @(), [object[]]$Branches = @(), [object[]]$Functions = @())
	{
		[PSCustomObject]@{
			data = @([PSCustomObject]@{
				files = @([PSCustomObject]@{ filename = $File; segments = $Segments; branches = $Branches })
				functions = $Functions
			})
		}
	}

	# A function whose body starts at the given line.
	# Region: [l1, c1, l2, c2, count, fileId, expandedFileId, kind]
	function New-Function([string]$File, [string]$Name, [int]$Line, [int]$Count = 0)
	{
		[PSCustomObject]@{
			name = $Name
			count = $Count
			filenames = @($File)
			regions = @(, @($Line, 1, ($Line + 1), 2, $Count, 0, 0, 0))
		}
	}

	# Stands in for llvm-cxxfilt, so that it can be mocked with the piped names bound to a parameter.
	# Inside the mock of a native command $_ is not the piped item. A function also takes precedence
	# over the native command and works without LLVM installed.
	function global:llvm-cxxfilt
	{
		param
		(
			[Parameter(ValueFromPipeline)]
			[string]$Name,

			[switch]$p
		)

		process { }
	}
}

AfterAll {
	Remove-Item function:llvm-cxxfilt
	Remove-Module Vasama.Actions -ErrorAction Ignore
}

Describe 'Format-MissingCoverage' {
	BeforeEach {
		# Resolve-RealPath requires the files to exist.
		$Root = (New-Item -ItemType Directory -Path "$TestDrive/$(New-Guid)").FullName
		$Source = (New-Item -ItemType File -Path "$Root/source.cpp").FullName

		# Names without an entry produce no output.
		$DemangledNames = @{}
		Mock llvm-cxxfilt -ModuleName Vasama.Actions {
			if ($DemangledNames.Contains($Name)) { $DemangledNames[$Name] }
		}
	}

	# The fixture is the export of Data/Coverage/sample.cpp built with Clang 22 and run once:
	#   clang++ -std=c++23 -O0 -fprofile-instr-generate -fcoverage-mapping sample.cpp -o sample
	#   LLVM_PROFILE_FILE=sample.profraw ./sample
	#   llvm-profdata merge -sparse sample.profraw -o sample.profdata
	#   llvm-cov export --format=text --instr-profile=sample.profdata ./sample
	# reduced to the fields that are read, with the source path replaced by @SOURCE@.
	# The expected lines and branches match `llvm-cov export --format=lcov` for the same run.
	Context 'with coverage from Clang' {
		BeforeEach {
			$Sample = Copy-Item "$DataRoot/sample.cpp" "$Root/sample.cpp" -PassThru
			$Json = "$Root/sample.json"
			# Escaped for JSON, for the backslashes of Windows paths:
			$Source = (ConvertTo-Json $Sample.FullName).Trim('"')
			(Get-Content -Raw "$DataRoot/sample.json").Replace('@SOURCE@', $Source) | Set-Content $Json

			$DemangledNames = @{
				'_ZN6sample12never_calledEi' = 'sample::never_called'
				'_ZNK6sample6widgetltERKS0_' = 'sample::widget::operator<'
			}
		}

		# Function names are not demangled on Windows yet (llvm-undname).
		It 'reports what the tests missed' -Skip:$IsWindows {
			Format-MissingCoverage -Path $Json -BasePath $Root | Should -Be @(
				'sample.cpp'
				'  uncovered functions:'
				'    never_called at 11'
				'    operator< at 33'
				'  uncovered lines: 11-15,33-35,51-55,73-75'
				'  partial branches at: 50,57,72,77'
			)
		}

		It 'accepts parsed coverage data' {
			$Coverage = Get-Content -Raw $Json | ConvertFrom-Json

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root |
				Should -Be (Format-MissingCoverage -Path $Json -BasePath $Root)
		}

		It 'prints the full path without a base path' {
			(Format-MissingCoverage -Path $Json)[0] | Should -Be $Sample.FullName
		}

		# twice<double> is never called, but twice<int> is.
		It 'does not report a template that one instantiation covers' {
			Format-MissingCoverage -Path $Json -BasePath $Root | Should -Not -Match 'twice'
		}
	}

	Context 'line coverage' {
		It 'formats single lines and ranges' {
			$Coverage = New-Coverage $Source -Segments @(
				@(1, 1, 0, $true, $true, $false),
				@(1, 10, 0, $false, $false, $false),
				@(2, 1, 1, $true, $true, $false),
				@(2, 10, 0, $false, $false, $false),
				@(3, 1, 0, $true, $true, $false), # Continues on 4 and 5.
				@(5, 10, 0, $false, $false, $false),
				@(6, 1, 1, $true, $true, $false),
				@(6, 10, 0, $false, $false, $false),
				@(7, 1, 0, $true, $true, $false),
				@(7, 10, 0, $false, $false, $false)
			)

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root |
				Should -Be @('source.cpp', '  uncovered lines: 1,3-5,7')
		}

		It 'takes the executed region on a line with several' {
			$Coverage = New-Coverage $Source -Segments @(
				@(1, 1, 0, $true, $true, $false),
				@(1, 10, 5, $true, $true, $false),
				@(1, 20, 0, $false, $false, $false)
			)

			Format-MissingCoverage -Coverage $Coverage | Should -BeNullOrEmpty
		}

		It 'counts a line inside an executed region as covered' {
			$Coverage = New-Coverage $Source -Segments @(
				@(1, 1, 1, $true, $true, $false),
				@(3, 1, 0, $false, $false, $false)
			)

			Format-MissingCoverage -Coverage $Coverage | Should -BeNullOrEmpty
		}

		# As in llvm-cov: the count of the region continuing from the previous line also applies.
		It 'counts a line as covered when an executed region continues into it' {
			$Coverage = New-Coverage $Source -Segments @(
				@(1, 1, 1, $true, $true, $false),
				@(2, 5, 0, $true, $true, $false),
				@(2, 10, 0, $false, $false, $false)
			)

			Format-MissingCoverage -Coverage $Coverage | Should -BeNullOrEmpty
		}

		It 'ignores skipped regions' {
			# E.g. code disabled by the preprocessor.
			$Coverage = New-Coverage $Source -Segments @(
				@(1, 1, 0, $false, $true, $false),
				@(3, 1, 0, $false, $false, $false)
			)

			Format-MissingCoverage -Coverage $Coverage | Should -BeNullOrEmpty
		}

		It 'omits fully covered files' {
			$Other = (New-Item -ItemType File -Path "$Root/other.cpp").FullName
			$Coverage = New-Coverage $Source -Segments @(
				@(1, 1, 0, $true, $true, $false),
				@(1, 10, 0, $false, $false, $false)
			)
			$Coverage.data[0].files += [PSCustomObject]@{
				filename = $Other
				segments = @(@(1, 1, 1, $true, $true, $false), @(1, 10, 0, $false, $false, $false))
				branches = @()
			}

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root |
				Should -Be @('source.cpp', '  uncovered lines: 1')
		}
	}

	Context 'branch coverage' {
		BeforeEach {
			$Covered = @(
				@(1, 1, 1, $true, $true, $false),
				@(9, 1, 0, $false, $false, $false)
			)
		}

		It 'reports a branch that only went one way' {
			$Coverage = New-Coverage $Source -Segments $Covered -Branches @(
				, @(5, 3, 5, 8, 1, 0, 0, 0, 4)
			)

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root |
				Should -Be @('source.cpp', '  partial branches at: 5')
		}

		It 'merges a branch across instantiations' {
			$Coverage = New-Coverage $Source -Segments $Covered -Branches @(
				@(5, 3, 5, 8, 1, 0, 0, 0, 4),
				@(5, 3, 5, 8, 0, 1, 0, 0, 4)
			)

			Format-MissingCoverage -Coverage $Coverage | Should -BeNullOrEmpty
		}

		It 'does not report branches on uncovered lines' {
			$Coverage = New-Coverage $Source -Segments @(
				@(5, 1, 0, $true, $true, $false),
				@(5, 20, 0, $false, $false, $false)
			) -Branches @(
				, @(5, 3, 5, 8, 0, 0, 0, 0, 4)
			)

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root |
				Should -Be @('source.cpp', '  uncovered lines: 5')
		}
	}

	Context 'function coverage' -Skip:$IsWindows {
		BeforeEach {
			$Segments = @(
				@(1, 1, 1, $true, $true, $false),
				@(99, 1, 0, $false, $false, $false)
			)
		}

		It 'demangles without parameter lists' {
			$DemangledNames = @{ '_Z1fv' = 'f' }
			$Coverage = New-Coverage $Source -Segments $Segments -Functions @(
				New-Function $Source '_Z1fv' 10
			)

			Format-MissingCoverage -Coverage $Coverage | Out-Null

			Should -Invoke llvm-cxxfilt -ModuleName Vasama.Actions -Times 1 -Exactly -ParameterFilter { $p }
		}

		It 'sorts uncovered functions by line' {
			$DemangledNames = @{ '_Z5firstv' = 'first'; '_Z6secondv' = 'second' }
			$Coverage = New-Coverage $Source -Segments $Segments -Functions @(
				New-Function $Source '_Z6secondv' 20
				New-Function $Source '_Z5firstv' 10
				New-Function $Source '_Z7coveredv' 30 -Count 1
			)

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root | Should -Be @(
				'source.cpp'
				'  uncovered functions:'
				'    first at 10'
				'    second at 20'
			)
		}

		It 'strips the file name prefix of static functions' {
			# Only the name without the prefix is demangled.
			$DemangledNames = @{ '_ZL6helperv' = 'helper' }
			$Coverage = New-Coverage $Source -Segments $Segments -Functions @(
				New-Function $Source 'source.cpp:_ZL6helperv' 10
			)

			(Format-MissingCoverage -Coverage $Coverage)[2] | Should -Be '    helper at 10'
		}

		It 'ignores functions without regions' {
			$DemangledNames = @{ '_Z6mappedv' = 'mapped' }
			$Unmapped = New-Function $Source '_Z8unmappedv' 20
			$Unmapped.regions = @()
			$Coverage = New-Coverage $Source -Segments $Segments -Functions @(
				New-Function $Source '_Z6mappedv' 10
				$Unmapped
			)

			Format-MissingCoverage -Coverage $Coverage -BasePath $Root |
				Should -Be @('source.cpp', '  uncovered functions:', '    mapped at 10')
		}

		It 'keeps the mangled names when demangling fails' {
			# Fewer names come back than were passed in.
			$DemangledNames = @{ '_Z1av' = 'a' }
			$Coverage = New-Coverage $Source -Segments $Segments -Functions @(
				New-Function $Source '_Z1av' 10
				New-Function $Source '_Z1bv' 20
			)

			(Format-MissingCoverage -Coverage $Coverage)[2..3] | Should -Be @('    _Z1av at 10', '    _Z1bv at 20')
		}

		# The demangled names are real `llvm-cxxfilt -p` output, except for the explicit return type.
		It 'shortens <Demangled> to <Expected>' -ForEach @(
			@{ Demangled = 'main'; Expected = 'main' }
			@{ Demangled = 'sample::never_called'; Expected = 'never_called' }
			@{ Demangled = 'ns::fixed<3>::get'; Expected = 'get' }
			@{ Demangled = 'sample::twice<int>'; Expected = 'twice' }
			@{ Demangled = 'int sample::twice<int>'; Expected = 'twice' }
			@{ Demangled = 'ns::make<std::__cxx11::basic_string<char, std::char_traits<char>, std::allocator<char>>>'; Expected = 'make' }
			@{ Demangled = 'std::__cxx11::basic_string<char, std::char_traits<char>, std::allocator<char>>::basic_string'; Expected = 'basic_string' }
			@{ Demangled = 'sample::widget::operator<'; Expected = 'operator<' }
			@{ Demangled = 'ns::cls::operator<<'; Expected = 'operator<<' }
			@{ Demangled = 'ns::cls::operator=='; Expected = 'operator==' }
			@{ Demangled = 'ns::cls::operator()'; Expected = 'operator()' }
			@{ Demangled = 'sample::widget::operator bool'; Expected = 'operator T' }
			@{ Demangled = 'ns::box<char>::operator int<int>'; Expected = 'operator T' }
			@{ Demangled = 'main::$_0::operator()'; Expected = 'operator()' }
			@{ Demangled = "ns::outer(int)::'lambda'(int)::operator()"; Expected = 'operator()' }
			@{ Demangled = "ns::cls::method(int) const &::'lambda'()::operator()"; Expected = 'operator()' }
			@{ Demangled = "int ns::greater<3>(ns::flag<(3 > 2)>, ns::fixed<(3 >> 1)>)::'lambda'()::operator()"; Expected = 'operator()' }
			@{ Demangled = "int ns::arrow<ns::ptr*>(ns::ptr*, decltype(fp->p))::'lambda'()::operator()"; Expected = 'operator()' }
			@{ Demangled = "int ns::spaceship<2>(ns::flag<2 <=> 2 == 0>)::'lambda'()::operator()"; Expected = 'operator()' }
		) {
			$DemangledNames = @{ '_Z1fv' = $Demangled }
			$Coverage = New-Coverage $Source -Segments $Segments -Functions @(
				New-Function $Source '_Z1fv' 10
			)

			(Format-MissingCoverage -Coverage $Coverage)[2] | Should -Be "    $Expected at 10"
		}
	}
}
