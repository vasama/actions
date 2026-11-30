function Resolve-RealPath
{
	[CmdletBinding()]
	param
	(
		[Parameter(Mandatory, ValueFromPipeline)]
		[string]$Path,

		[int]$MaxSymbolicLinks=40
	)

	process
	{
		$Separators = [char[]]@(
			[IO.Path]::DirectorySeparatorChar,
			[IO.Path]::AltDirectorySeparatorChar)

		$SplitOptions = [StringSplitOptions]::RemoveEmptyEntries

		if (![IO.Path]::IsPathRooted($Path))
		{
			$Path = Join-Path $PWD.ProviderPath $Path
		}

		$Current = [IO.Path]::GetPathRoot($Path)
		$Pending = [Collections.Generic.List[string]]::new()
		$Pending.AddRange($Path.Substring($Current.Length).Split($Separators, $SplitOptions))
		$LinkCount = 0

		while ($Pending.Count -gt 0)
		{
			$Part = $Pending[0]
			$Pending.RemoveAt(0)

			if ($Part -eq '.')
			{
				continue
			}

			if ($Part -eq '..')
			{
				# $Current is already physical, so '..' goes to the real parent (like realpath).
				$Current = [IO.Path]::GetDirectoryName($Current) ?? $Current
				continue
			}

			$Next = [IO.Path]::Join($Current, $Part)
			$Target = (Get-Item -LiteralPath $Next -Force -ErrorAction Stop).LinkTarget

			if (!$Target)
			{
				$Current = $Next
				continue
			}

			if (++$LinkCount -gt $MaxSymbolicLinks)
			{
				throw "Too many levels of symbolic links: '$Path'"
			}

			# A relative target resolves against the link's parent, which is $Current.
			if ([IO.Path]::IsPathRooted($Target))
			{
				$Current = [IO.Path]::GetPathRoot($Target)
				$Target = $Target.Substring($Current.Length)
			}

			# Put the target's components back on the queue so that links inside the target get resolved too.
			$Pending.InsertRange(0, $Target.Split($Separators, $SplitOptions))
		}

		return $Current
	}
}
