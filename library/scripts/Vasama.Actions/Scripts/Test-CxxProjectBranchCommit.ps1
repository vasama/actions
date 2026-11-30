[CmdletBinding(PositionalBinding=$false)]
param
(
	[Parameter(Mandatory)]
	[string]$ProjectPath,


	[Parameter(ParameterSetName = 'Lint', Mandatory)]
	[switch]$Lint,

	[Parameter(ParameterSetName = 'Lint')]
	[string]$ClangFormatConfig=$null,

	[Parameter(ParameterSetName = 'Lint')]
	[switch]$SkipFormatting,


	[Parameter(ParameterSetName = 'Test', Mandatory)]
	[switch]$Test,

	[Parameter(ParameterSetName = 'Test')]
	[string]$Config=$null
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

Import-Module "$PSScriptRoot/.."

switch ($PSCmdlet.ParameterSetName)
{
	'Lint'
	{
		# Check package_info.json
		if (!(Test-PackageInfo -Path $ProjectPath))
		{
			throw 'Invalid package_info.json'
		}

		# clang-format
		if (!$SkipFormatting -and !(Test-CxxProjectFormatting $ProjectPath -Config $ClangFormatConfig))
		{
			throw 'Incorrectly formatted sources'
		}
	}

	'Test'
	{
		$SetupScript = $ENV:VSM_CXX_PROJECT_SETUP

		if ($SetupScript)
		{
			& (Convert-Path $SetupScript)
		}

		Invoke-CxxTestingWorkflow $ProjectPath `
			-Configuration ($Config ? $Config : 'Release') `
			-ConanBuild missing
	}
}
