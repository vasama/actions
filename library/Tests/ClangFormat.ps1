# Shared by the tests that run clang-format. Dot-source in BeforeDiscovery.

# The tests compare against what clang-format produces, which changes between major versions, and the module's style
# uses options of recent versions. They only run with this major version and are skipped with any other.
$ClangFormatMajorVersion = 23

function Test-ClangFormat
{
	$Command = Get-Command clang-format -CommandType Application -ErrorAction Ignore | Select-Object -First 1

	return $Command -and
		"$(& $Command --version)" -match 'clang-format version (\d+)\.' -and
		[int]$Matches[1] -eq $ClangFormatMajorVersion
}
