function Format-MissingCoverage
{
	[CmdletBinding(DefaultParameterSetName = 'ByPath')]
	param
	(
		[Parameter(ParameterSetName = 'ByPath', Mandatory)]
		[string]$Path,

		[Parameter(ParameterSetName = 'ByData', Mandatory)]
		[PSCustomObject]$Coverage,

		# If specified, file paths are made relative to this directory.
		[string]$BasePath = $null
	)

	function Format-Ranges([System.Collections.Generic.List[int]]$Lines)
	{
		$Parts = [System.Collections.Generic.List[string]]::new()

		for ($i = 0; $i -lt $Lines.Count; ++$i)
		{
			$First = $Lines[$i]
			$Last = $First

			while ($i + 1 -lt $Lines.Count -and $Lines[$i + 1] -eq $Last + 1)
			{
				$Last = $Lines[++$i]
			}

			$Parts.Add($First -eq $Last ? "$First" : "$First-$Last")
		}

		return $Parts -join ','
	}

	function Get-UnqualifiedName([string]$Name)
	{
		# Reduces a name demangled with llvm-cxxfilt -p to its last part, without
		# scope qualification or the template argument list following the name.
		# Conversion operators are printed as 'operator T'.
		$Depth = 0
		$Start = 0        # Start of the current part.
		$Template = $null # Start of the template arguments of the current part, if any.
		$Operator = $false

		for ($i = 0; $i -lt $Name.Length; ++$i)
		{
			$Rest = $Name.Substring($i)

			if ($Depth -eq 0 -and $i -eq $Start -and $Rest -match '^operator\b\s*(\(\)|\[\]|<=>|->\*?|<<=?|>>=?|[-+*/%^&|!=<>]=?|&&|\|\||\+\+|--|~|,)?')
			{
				$i += $Matches[0].Length - 1
				# Conversion operators: the type may contain '::'.
				$Operator = !$Matches[1]
				continue
			}

			# Operators in template argument expressions. The demangler puts spaces
			# around binary operators, but not around '->'. Template brackets never
			# have a space before them.
			if ($Rest -match '^(?: (?:<=>|<<=?|>>=?|[<>]=?) |->\*?)')
			{
				$i += $Matches[0].Length - 1
				continue
			}

			if ($Name[$i] -eq '<' -and $Depth -eq 0 -and !$Operator -and $null -eq $Template)
			{
				$Template = $i
			}

			switch ($Name[$i])
			{
				{ $_ -in '<', '(', '[', '{' } { ++$Depth }
				{ $_ -in '>', ')', ']', '}' } { $Depth = [Math]::Max(0, $Depth - 1) }
				'(' { $Operator = $false }
				':'
				{
					if ($Depth -eq 0 -and !$Operator -and $i + 1 -lt $Name.Length -and $Name[$i + 1] -eq ':')
					{
						$Start = $i + 2
						$Template = $null
						++$i
					}
				}
				' '
				{
					# The return type of a function template precedes its name.
					# Qualifiers follow the parameters of an enclosing function.
					if ($Depth -eq 0 -and !$Operator -and $Rest -notmatch '^ (?:const|volatile|&)')
					{
						$Start = $i + 1
						$Template = $null
					}
				}
			}
		}

		# A conversion operator in the last part has no parameter list (-p), so
		# the flag is still set.
		if ($Operator) { return 'operator T' }

		return $Name.Substring($Start, ($Template ?? $Name.Length) - $Start)
	}

	if ($PSCmdlet.ParameterSetName -eq 'ByPath')
	{
		$Coverage = ConvertFrom-Json (Get-Content -Raw -LiteralPath $Path)
	}

	if ($BasePath)
	{
		$BasePath = Resolve-RealPath $BasePath
	}

	foreach ($Export in $Coverage.data)
	{
		# Group functions by location, merging template instantiations.
		# Keyed by file, then by start line of the function body.
		$FunctionsByFile = @{}
		foreach ($Function in $Export.functions)
		{
			if (!$Function.regions) { continue }

			$Region = $Function.regions[0]
			$FileName = $Function.filenames[$Region[5]]
			$Line = [int]$Region[0]

			$Functions = $FunctionsByFile[$FileName]
			if (!$Functions)
			{
				$Functions = $FunctionsByFile[$FileName] = @{}
			}

			$Existing = $Functions["$Line"]
			if ($Existing)
			{
				$Existing.Executions += [double]$Function.count
			}
			else
			{
				# Static functions are prefixed by their file name:
				$Name = $Function.name -replace '^[^:]+:(?=_Z|\?)', ''

				$Functions["$Line"] = @{
					Name = $Name
					Line = $Line
					Executions = [double]$Function.count
				}
			}
		}

		$Results = [System.Collections.Generic.List[object]]::new()

		foreach ($File in $Export.files | Sort-Object filename)
		{
			# Line coverage, computed from the segments the same way as llvm-cov.
			# Segment: [line, column, count, hasCount, isRegionEntry, isGapRegion]
			$Segments = $File.segments
			$Uncovered = [System.Collections.Generic.List[int]]::new()
			$UncoveredSet = [System.Collections.Generic.HashSet[int]]::new()

			$Wrapped = $null
			$Index = 0

			while ($Index -lt $Segments.Count)
			{
				$Line = [int]$Segments[$Index][0]

				$Regions = 0
				$Count = 0.0
				$StartOfSkipped = !$Segments[$Index][3] -and $Segments[$Index][4]

				for (; $Index -lt $Segments.Count -and $Segments[$Index][0] -eq $Line; ++$Index)
				{
					$Segment = $Segments[$Index]
					$IsGap = $Segment.Count -gt 5 -and $Segment[5]

					if (!$IsGap -and $Segment[3] -and $Segment[4])
					{
						++$Regions
						$Count = [Math]::Max($Count, [double]$Segment[2])
					}
				}

				$WrappedHasCount = $null -ne $Wrapped -and $Wrapped[3]
				$Mapped = !$StartOfSkipped -and ($WrappedHasCount -or $Regions -gt 0)

				if ($Mapped -and $WrappedHasCount)
				{
					$Count = [Math]::Max($Count, [double]$Wrapped[2])
				}

				if ($Mapped -and $Count -eq 0)
				{
					$Uncovered.Add($Line)
					[void]$UncoveredSet.Add($Line)
				}

				# Lines strictly between this and the next segment line are wrapped by the
				# last segment of this line, which alone determines their coverage.
				$Last = $Segments[$Index - 1]
				$Next = $Index -lt $Segments.Count ? [int]$Segments[$Index][0] : $Line + 1

				if ($Last[3] -and $Last[2] -eq 0)
				{
					for ($Interior = $Line + 1; $Interior -lt $Next; ++$Interior)
					{
						$Uncovered.Add($Interior)
						[void]$UncoveredSet.Add($Interior)
					}
				}

				$Wrapped = $Last
			}

			$Uncovered.Sort()

			# Branches, merged across instantiations by location.
			# Branch: [l1, c1, l2, c2, trueCount, falseCount, fileId, expandedFileId, kind]
			$Branches = @{}
			foreach ($Branch in $File.branches)
			{
				$Key = "$($Branch[0]):$($Branch[1])-$($Branch[2]):$($Branch[3])"
				$Existing = $Branches[$Key]

				if ($Existing)
				{
					$Existing.True = [Math]::Max($Existing.True, [double]$Branch[4])
					$Existing.False = [Math]::Max($Existing.False, [double]$Branch[5])
				}
				else
				{
					$Branches[$Key] = @{ Line = [int]$Branch[0]; True = [double]$Branch[4]; False = [double]$Branch[5] }
				}
			}

			$PartialSet = [System.Collections.Generic.SortedSet[int]]::new()
			foreach ($Branch in $Branches.Values)
			{
				if (($Branch.True -eq 0 -or $Branch.False -eq 0) -and !$UncoveredSet.Contains($Branch.Line))
				{
					[void]$PartialSet.Add($Branch.Line)
				}
			}

			$UncoveredFunctions = @()
			$Functions = $FunctionsByFile[$File.filename]
			if ($Functions)
			{
				$UncoveredFunctions = @($Functions.Values | Where-Object Executions -eq 0 | Sort-Object Line)
			}

			if (!$Uncovered.Count -and !$PartialSet.Count -and !$UncoveredFunctions) { continue }

			$Results.Add(@{
				File = $File
				Uncovered = $Uncovered
				Partial = [System.Collections.Generic.List[int]]::new($PartialSet)
				Functions = $UncoveredFunctions
			})
		}

		# Demangle all function names in a single invocation.
		$AllFunctions = @($Results | ForEach-Object { $_.Functions })

		if ($AllFunctions)
		{
			if ($IsWindows)
			{
				# TODO: Add llvm-undname support
			}
			else
			{
				$Demangled = @($AllFunctions.Name | & llvm-cxxfilt -p)

				if ($Demangled.Count -eq $AllFunctions.Count)
				{
					for ($i = 0; $i -lt $AllFunctions.Count; ++$i)
					{
						$AllFunctions[$i].Name = Get-UnqualifiedName $Demangled[$i]
					}
				}
			}
		}

		foreach ($Result in $Results)
		{
			$FilePath = Resolve-RealPath $Result.File.filename

			if ($BasePath)
			{
				$FilePath = [System.IO.Path]::GetRelativePath($BasePath, $FilePath)
			}

			Write-Output $FilePath

			if ($Result.Functions)
			{
				Write-Output '  uncovered functions:'
				foreach ($Function in $Result.Functions)
				{
					Write-Output "    $($Function.Name) at $($Function.Line)"
				}
			}

			if ($Result.Uncovered.Count)
			{
				Write-Output "  uncovered lines: $(Format-Ranges $Result.Uncovered)"
			}

			if ($Result.Partial.Count)
			{
				Write-Output "  partial branches at: $($Result.Partial -join ',')"
			}
		}
	}
}
