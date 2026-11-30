class ConanIndex
{
	[string]$_IndexPath
	[string]$_ConanfileVersion = 'v1'

	ConanIndex([string]$IndexPath)
	{
		$this._IndexPath = Convert-Path -LiteralPath $IndexPath
	}

	[string] _GetRecipeConfigPath([string]$PackageName)
	{
		return "$($this._IndexPath)/recipes/$PackageName/config.yml"
	}

	[string] _GetConanfileVersion([string]$PackageName, [string]$PackageVersion)
	{
		return python "$script:ModuleRoot/Python/Conan/read_recipe_config.py" `
			--config $this._GetRecipeConfigPath($PackageName) `
			--version $PackageVersion `
			--get-folder
	}

	[string] _GetVersionedRecipePath([string]$PackageName, [string]$ConanfileVersion)
	{
		return "$($this._IndexPath)/recipes/$PackageName/$ConanfileVersion"
	}

	[string] _GetRecipePath([string]$PackageName, [string]$PackageVersion)
	{
		$ConanfileVersion = $this._GetConanfileVersion($PackageName, $PackageVersion)
		if (!$ConanfileVersion)
		{
			throw "The requested recipe version is not available: '$PackageName/$PackageVersion'"
		}

		return $this._GetVersionedRecipePath($PackageName, $ConanfileVersion)
	}

	[PSCustomObject] UpdatePackage(
		[string]$PackageName,
		[string]$PackageVersion,
		[string]$ArchiveUrl,
		[string]$ArchiveHash,
		[string]$RecipeUrl)
	{
		$ConanfileVersion = $this._ConanfileVersion
		$RecipeConfigPath = $this._GetRecipeConfigPath($PackageName)

		$OldConanfileVersion = $this._GetConanfileVersion($PackageName, $PackageVersion)
		if ($OldConanfileVersion -and $OldConanfileVersion -ne $ConanfileVersion)
		{
			throw 'The incompatible existing recipe may not be overwritten.'
		}

		$RecipePath = $this._GetVersionedRecipePath($PackageName, $ConanfileVersion)

		$ConanfilePath = "$RecipePath/conanfile.py"
		$ConandataPath = "$RecipePath/conandata.yml"

		if (Test-Path -PathType Leaf -LiteralPath $ConanfilePath)
		{
			$Header = Get-Content -LiteralPath $ConanfilePath -TotalCount 1
			if ($Header -cnotmatch "^# VSM-CONANFILE-$ConanfileVersion`$")
			{
				throw 'The incompatible existing recipe may not be overwritten.'
			}
		}

		$TempPath = [System.IO.Path]::GetTempPath()
		$TempPath = "$TempPath/$((New-Guid).ToString('N'))"
		New-Item -ItemType Directory -Path $TempPath

		try
		{
			$ArchivePath = "$TempPath/archive.tar.gz"
			$SourcePath = "$TempPath/source"

			# Download and verify the package archive:
			Invoke-WebRequest $ArchiveUrl -OutFile $ArchivePath

			$SourceHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $ArchivePath).Hash.ToLowerInvariant()
			if ($SourceHash -ne $ArchiveHash.ToLowerInvariant())
			{
				throw "Archive hash mismatch: $SourceHash does not match expected $ArchiveHash"
			}

			# Extract the package source archive:
			New-Item -ItemType Directory -Path $SourcePath
			tar -xzf $ArchivePath -C $SourcePath

			# Create the recipe directory if it does not already exist:
			New-Item -ErrorAction SilentlyContinue -ItemType Directory -Path $RecipePath

			$ConandataArguments = @()

			if ($RecipeUrl)
			{
				$ConandataArguments += "--recipe-url=$RecipeUrl"
			}

			python "$script:ModuleRoot/Python/Conan/update_conandata.py" `
				--source $SourcePath `
				--name $PackageName `
				--version $PackageVersion `
				--src-url $ArchiveUrl `
				--src-hash $ArchiveHash `
				@ConandataArguments `
				$ConandataPath
		}
		finally
		{
			Remove-Item -LiteralPath $TempPath -Recurse -Force
		}

		# Copy the latest conanfile.py to the recipe directory:
		Copy-Item `
			-LiteralPath "$script:ModuleRoot/ConanIndex/conanfile_$ConanfileVersion.py" `
			-Destination $ConanfilePath

		# Update recipe config.yml, required by the local recipes index:
		python "$script:ModuleRoot/Python/Conan/update_recipe_config.py" `
			--version $PackageVersion `
			--folder $ConanfileVersion `
			$RecipeConfigPath

		return @{
			ConfigPath = $RecipeConfigPath
			RecipePath = $RecipePath
		}
	}

	[void] CreatePackage([string]$PackageName, [string]$PackageVersion)
	{
		conan create `
			--name $PackageName `
			--version $PackageVersion `
			--build missing `
			$this._GetRecipePath($PackageName, $PackageVersion)
	}

	[void] ExportPackage(
		[string]$PackageName,
		[string]$PackageVersion,
		[string]$PackageUser,
		[string]$PackageChannel)
	{
		if ($PackageChannel -and !$PackageUser)
		{
			throw 'Specifying package channel also requires specifying package user'
		}

		$Arguments = [System.Collections.Generic.List[string]]::new()

		if ($PackageUser)
		{
			$Arguments.Add("--user=$PackageUser")
		}

		if ($PackageChannel)
		{
			$Arguments.Add("--channel=$PackageChannel")
		}

		conan export `
			--name $PackageName `
			--version $PackageVersion `
			@Arguments `
			$this._GetRecipePath($PackageName, $PackageVersion)
	}

	[void] UploadPackage(
		[string]$Remote,
		[string]$PackageName,
		[string]$PackageVersion,
		[string]$PackageUser,
		[string]$PackageChannel)
	{
		if ($PackageChannel -and !$PackageUser)
		{
			throw 'Specifying package channel also requires specifying package user'
		}

		$Reference = "$PackageName/$PackageVersion"

		if ($PackageUser)
		{
			$Reference = "$Reference@$PackageUser"

			if ($PackageChannel)
			{
				$Reference = "$Reference/$PackageChannel"
			}
		}

		conan upload --remote $Remote --check $Reference
	}
}
