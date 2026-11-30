function Test-CxxProjectFormatting
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Position=0)]
		[string]$ProjectPath='.',

		[string]$Config=$null
	)

	if (!$Config)
	{
		$Config = "$script:ModuleRoot/Data/clang-format.yaml"
	}

	$Config = Convert-Path -LiteralPath $Config

	$Source = @(Find-GitFiles -Path $ProjectPath -Pattern '*.[hci]', '*.[hci]pp')
	$Status = $true

	if ($Source)
	{
		$PSNativeCommandUseErrorActionPreference = $false
		clang-format --style=file:$Config --dry-run --Werror @Source
		$Status = $LastExitCode -eq 0
	}

	return $Status
}
