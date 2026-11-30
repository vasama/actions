# Installs the module's Conan configuration into the Conan home and generates the vsm-host profile
# and a vsm-<compiler> profile for each compiler found on this machine.
# Returns the names of the generated profiles.
function Install-ConanConfig
{
	[CmdletBinding()]
	param
	(
		# Also generate the default profile, for the platform's default compiler.
		[switch]$DefaultProfile,

		[string]$Tag=$null
	)

	if (!("$(cmake --version)" -cmatch 'cmake version (\d+\.\d+\.\d+)\b'))
	{
		throw 'Unable to detect CMake version'
	}

	$HostSections = [ordered]@{
		platform_tool_requires = @("cmake/$($Matches[1])")
	}

	if ($Tag)
	{
		$HostSections['conf'] = [ordered]@{
			'tools.cmake.cmake_layout:build_folder_vars' = "[`"const.$Tag`"]"
		}
	}

	$Profiles = [ordered]@{
		'vsm-host' = ConvertTo-ConanProfile -Sections $HostSections
	}

	foreach ($Entry in (Get-ConanCompilerProfiles).GetEnumerator())
	{
		$Profiles["vsm-$($Entry.Key)"] = $Entry.Value
	}

	if ($Profiles.Count -eq 1)
	{
		Write-Warning 'No supported compilers found'
	}

	if ($DefaultProfile)
	{
		$Compiler = Get-PlatformDefaultCompiler

		if (!$Profiles.Contains("vsm-$Compiler"))
		{
			throw "Unable to generate the default profile: $Compiler was not found"
		}

		$Settings = [ordered]@{ build_type = 'Debug' }

		if ($IsWindows)
		{
			$Settings['compiler.runtime_type'] = 'Debug'
		}

		$Profiles['default'] = ConvertTo-ConanProfile -Include "vsm-$Compiler" -Sections @{ settings = $Settings }
	}

	# Running Conan for the first time also creates the Conan home.
	conan config install (Convert-Path -LiteralPath "$script:ModuleRoot/Data/Conan/Config") | Out-Host

	$ProfilesDirectory = Join-Path (conan config home) 'profiles'
	New-Item -ItemType Directory -Force -Path $ProfilesDirectory | Out-Null

	foreach ($Entry in $Profiles.GetEnumerator())
	{
		Write-Verbose "Generating Conan profile '$($Entry.Key)'"
		Set-Content -LiteralPath (Join-Path $ProfilesDirectory $Entry.Key) -Value $Entry.Value
	}

	return @($Profiles.Keys)
}
