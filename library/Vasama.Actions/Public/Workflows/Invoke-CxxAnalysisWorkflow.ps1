function Invoke-CxxAnalysisWorkflow
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Mandatory, Position=0)]
		[string]$Analysis,

		[Parameter(Position=1)]
		[string]$ProjectPath='.',

		[string]$Compiler=$null,
		[string]$Configuration='Debug',

		[string[]]$ConanBuild=@(),

		[string]$Output=$null,
		[switch]$PrintCommands,

		[int]$Parallelism=[System.Environment]::ProcessorCount
	)

	if ($Parallelism -lt 1)
	{
		throw "Level of parallelism is too low: $Parallelism"
	}

	$Project = New-CxxProject `
		-ProjectPath $ProjectPath `
		-BuildSystem 'ninja' `
		-Compiler $Compiler `
		-Configuration $Configuration `

	# conan install
	Install-CxxConanDependencies $Project -Build $ConanBuild

	# cmake
	Invoke-CxxProjectConfiguration $Project

	# clang-tidy / intellisense / ...
	$Results = Invoke-CxxProjectAnalysis $Project $Analysis -Parallelism $Parallelism

	if ($Results)
	{
		$Content = $Results | ForEach-Object `
		{
			if ($PrintCommands)
			{
				Write-Output $_.Expression
			}
	
			Write-Output $_.Output
			Write-Output ''
		}

		if ($Output)
		{
			Set-Content -LiteralPath $Output $Content
		}
		else
		{
			Write-Output $Content
		}
	}
	elseif ($Output)
	{
		Set-Content -LiteralPath $Output ""
	}

	return !$Results
}
