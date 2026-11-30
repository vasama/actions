# Shared setup for the integration tests. Dot-source in BeforeDiscovery and BeforeAll.

$IntegrationData = "$PSScriptRoot/Data"
$IntegrationModule = "$ModuleRoot/Vasama.Actions.psd1"

function Test-IntegrationTool([string[]]$Name)
{
	foreach ($Tool in $Name)
	{
		if (!(Get-Command $Tool -CommandType Application -ErrorAction Ignore))
		{
			return $false
		}
	}
	return $true
}

# The tests run on Linux and Windows on x86-64. On Windows, run them from a Visual Studio developer
# environment (Set-VcVars), which also puts Visual Studio's CMake and Ninja on the PATH.
function Test-IntegrationPlatform
{
	return ($IsLinux -or $IsWindows) -and
		[Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'X64' -and
		(Test-IntegrationTool conan, cmake, ninja)
}

# The compiler and build system that the workflows use when none is given.
$IntegrationDefaultCompiler = $IsWindows ? 'msvc' : 'gcc'
$IntegrationDefaultBuildSystem = $IsWindows ? 'visual-studio' : 'ninja'

# Uses the same detection as Install-ConanConfig.
function Test-IntegrationCompiler([string]$Compiler)
{
	if (!(Test-IntegrationPlatform))
	{
		return $false
	}

	$Module = Get-Module Vasama.Actions
	if (!$Module)
	{
		$Module = Import-Module $IntegrationModule -PassThru
	}

	if ($IsWindows)
	{
		return $Compiler -in @((& $Module { Get-ConanCompilerProfiles }).Keys)
	}

	return $Compiler -in 'gcc', 'clang' -and [bool](& $Module { param($Compiler) Find-UnixCompiler $Compiler } $Compiler)
}

# The path of an executable that the test project builds into a build directory.
# Visual Studio builds into a subdirectory per configuration.
function Get-TestExecutablePath
{
	param
	(
		[string]$BuildDirectory,
		[string]$Name,
		[string]$Configuration,
		[string]$BuildSystem = 'ninja'
	)

	if ($BuildSystem -eq 'visual-studio')
	{
		$BuildDirectory = Join-Path $BuildDirectory $Configuration
	}

	return Join-Path $BuildDirectory "$Name$($IsWindows ? '.exe' : '')"
}

# Points CONAN_HOME at a new directory and configures it like a CI runner:
# Install-ConanConfig with the default profile, no remotes and the test recipes exported.
function Initialize-TestConanHome([string]$Path)
{
	$ErrorActionPreference = 'Stop'
	$PSNativeCommandUseErrorActionPreference = $true

	$Path = (New-Item -ItemType Directory -Force -Path $Path).FullName
	$env:CONAN_HOME = $Path

	Install-ConanConfig -DefaultProfile | Out-Null

	# Nothing may be fetched from the network: dependencies come from exported recipes.
	conan remote remove '*' *> $null

	foreach ($Recipe in Get-ChildItem -Directory "$IntegrationData/Recipes")
	{
		conan export $Recipe.FullName *> $null
	}

	return $Path
}

# A directory outside TestDrive: Pester removes what a block created in TestDrive when the block ends,
# which would delete build folders from the Conan cache and builds from earlier blocks.
function New-IntegrationDirectory
{
	$Path = [IO.Path]::Join([IO.Path]::GetTempPath(), "vsm-integration-$([IO.Path]::GetRandomFileName())")
	return (New-Item -ItemType Directory -Path $Path).FullName
}

# Copies the test project, so that the build and the files Conan writes into it stay out of the repository.
function Copy-TestProject([string]$Path)
{
	Copy-Item -Recurse "$IntegrationData/TestProject" $Path
	return (Resolve-Path $Path).Path
}
