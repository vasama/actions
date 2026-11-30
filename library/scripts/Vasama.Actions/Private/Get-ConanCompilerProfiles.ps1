# Generates the vsm-<compiler> profiles for the compilers found on this machine.
# Returns an ordered dictionary of compiler name to profile lines.
function Get-ConanCompilerProfiles
{
	$Architecture = Get-ConanArchitecture

	if ($IsWindows)
	{
		return Get-WindowsConanCompilerProfiles $Architecture
	}

	return Get-UnixConanCompilerProfiles $Architecture ($IsMacOS ? 'Macos' : 'Linux')
}

function Get-UnixConanCompilerProfiles
{
	param
	(
		[Parameter(Mandatory)]
		[string]$Architecture,

		[Parameter(Mandatory)]
		[ValidateSet('Linux', 'Macos')]
		[string]$OS
	)

	$Profiles = [ordered]@{}

	foreach ($Compiler in 'gcc', 'clang')
	{
		$Found = Find-UnixCompiler $Compiler

		if (!$Found)
		{
			Write-Verbose "No $Compiler found"
			continue
		}

		$LibCxx = ($OS -eq 'Macos' -and $Compiler -eq 'clang') ? 'libc++' : 'libstdc++11'
		$CompilerExecutables = ConvertTo-Json -Compress ([ordered]@{ c = $Found.C; cpp = $Found.Cxx })

		$Sections = [ordered]@{
			settings = [ordered]@{
				'arch' = $Architecture
				'compiler' = $Found.Apple ? 'apple-clang' : $Compiler
				'compiler.cppstd' = '23'
				'compiler.libcxx' = $LibCxx
				'compiler.version' = $Found.Version
				'os' = $OS
			}
			conf = [ordered]@{
				'tools.build:compiler_executables' = $CompilerExecutables
			}
		}

		$Profiles[$Compiler] = ConvertTo-ConanProfile -Include 'vsm-host' -Sections $Sections
	}

	return $Profiles
}

function Get-WindowsConanCompilerProfiles
{
	param
	(
		[Parameter(Mandatory)]
		[string]$Architecture
	)

	$Profiles = [ordered]@{}

	# All compilers use the MSVC runtime, so nothing can be generated without Visual Studio.
	$VisualStudio = Get-VisualStudioInstance

	if (!$VisualStudio)
	{
		Write-Verbose 'No Visual Studio with the C++ tools found'
		return $Profiles
	}

	$VsPath = $VisualStudio.installationPath
	$VsVersion = ([version]$VisualStudio.installationVersion).Major
	# The CMake generator name has the product year, e.g. 'Visual Studio 18 2026'. Only the display name has it:
	# catalog.productLineVersion was the year up to Visual Studio 2022, but is the major version (18) from 2026 on.
	if ($VisualStudio.displayName -notmatch '\b(20\d\d)\b')
	{
		throw "Unable to determine the product year of '$($VisualStudio.displayName)'"
	}
	$Generator = "Visual Studio $VsVersion $($Matches[1])"
	$Toolset = Get-MsvcToolsetVersion $VsPath

	$VisualStudioConf = [ordered]@{
		'tools.cmake.cmaketoolchain:generator' = $Generator
		'tools.microsoft.msbuild:vs_version' = $VsVersion
	}

	$Sections = [ordered]@{
		settings = [ordered]@{
			'arch' = $Architecture
			'compiler' = 'msvc'
			'compiler.cppstd' = '23'
			'compiler.runtime' = 'dynamic'
			'compiler.version' = $Toolset.CompilerVersion
			'os' = 'Windows'
		}
		conf = $VisualStudioConf
	}

	$Profiles['msvc'] = ConvertTo-ConanProfile -Include 'vsm-host' -Sections $Sections

	$ClangSettings = {
		param($Version)
		[ordered]@{
			'arch' = $Architecture
			'compiler' = 'clang'
			'compiler.cppstd' = '23'
			'compiler.runtime' = 'dynamic'
			'compiler.runtime_version' = $Toolset.RuntimeVersion
			'compiler.version' = $Version
			'os' = 'Windows'
		}
	}

	$Builtins = "clang_rt.builtins-$($Architecture -eq 'x86' ? 'i386' : 'x86_64')"

	# MSBuild uses the LLVM bundled with Visual Studio unless LLVMInstallDir points elsewhere.
	$LlvmBin = $env:LLVMInstallDir ?
		(Join-Path $env:LLVMInstallDir 'bin') :
		(Join-Path $VsPath ($Architecture -eq 'x86' ? 'VC/Tools/Llvm/bin' : 'VC/Tools/Llvm/x64/bin'))

	$ClangCl = Join-Path $LlvmBin 'clang-cl.exe'

	if (Test-Path -PathType Leaf -LiteralPath $ClangCl)
	{
		$Conf = [ordered]@{
			'tools.build:exelinkflags+' = ConvertTo-Json -Compress @("$Builtins.lib")
			'tools.build:sharedlinkflags+' = ConvertTo-Json -Compress @("$Builtins.lib")
		}
		foreach ($Entry in $VisualStudioConf.GetEnumerator())
		{
			$Conf[$Entry.Key] = $Entry.Value
		}

		$Profiles['clang-cl'] = ConvertTo-ConanProfile -Include 'vsm-host' -Sections ([ordered]@{
			settings = & $ClangSettings (Get-CompilerMajorVersion $ClangCl)
			conf = $Conf
		})
	}
	else
	{
		Write-Verbose "No clang-cl found at '$ClangCl'"
	}

	$Clang = Get-Command -CommandType Application -Name 'clang++' -ErrorAction Ignore | Select-Object -First 1

	if ($Clang)
	{
		$Profiles['clang'] = ConvertTo-ConanProfile -Include 'vsm-host' -Sections ([ordered]@{
			settings = & $ClangSettings (Get-CompilerMajorVersion $Clang.Source)
			conf = [ordered]@{
				'tools.build:compiler_executables' = ConvertTo-Json -Compress ([ordered]@{ c = 'clang'; cpp = 'clang++' })
				'tools.build:exelinkflags+' = ConvertTo-Json -Compress @("-l$Builtins")
				'tools.build:sharedlinkflags+' = ConvertTo-Json -Compress @("-l$Builtins")
				'tools.cmake.cmaketoolchain:generator' = 'Ninja'
			}
		})
	}
	else
	{
		Write-Verbose 'No clang++ found'
	}

	return $Profiles
}
