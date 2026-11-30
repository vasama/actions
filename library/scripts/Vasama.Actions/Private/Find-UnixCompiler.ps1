# Finds the newest GCC or Clang on the PATH, either unversioned (g++) or with a version suffix (g++-15).
# Returns $null if none is found.
function Find-UnixCompiler
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory)]
		[ValidateSet('gcc', 'clang')]
		[string]$Compiler
	)

	$C, $Cxx = switch ($Compiler)
	{
		'gcc' { 'gcc', 'g++' }
		'clang' { 'clang', 'clang++' }
	}

	$Pattern = "^$([regex]::Escape($Cxx))(-\d+)?$"

	$Candidates =
		Get-Command -CommandType Application -Name $Cxx, "$Cxx-*" -ErrorAction Ignore |
		Where-Object Name -Match $Pattern |
		Sort-Object Name -Unique

	$Best = $null

	foreach ($Candidate in $Candidates)
	{
		$Suffix = $Candidate.Name.Substring($Cxx.Length)
		$CName = "$C$Suffix"

		if (!(Get-Command -CommandType Application -Name $CName -ErrorAction Ignore))
		{
			continue
		}

		# On macOS gcc and g++ are usually Apple Clang.
		$Banner = Get-CompilerBanner $Candidate.Name
		if (($Banner -match 'clang') -ne ($Compiler -eq 'clang'))
		{
			continue
		}

		$Found = [PSCustomObject]@{
			C = $CName
			Cxx = $Candidate.Name
			Version = [int](Get-CompilerMajorVersion $Candidate.Name)
			Apple = $Banner -match 'Apple clang'
		}

		# On a tie prefer the unversioned name, which sorts first.
		if (!$Best -or $Found.Version -gt $Best.Version)
		{
			$Best = $Found
		}
	}

	return $Best
}
