if (!$ENV:VSM_GIT_BRANCH_DATA)
{
	throw 'VSM_GIT_BRANCH_DATA is not set'
}

$ErrorActionPreference = 'Stop'

$Data = ConvertFrom-Json -AsHashtable $ENV:VSM_GIT_BRANCH_DATA
$Parameters = $Data.Parameters ?? @{}
$Arguments = @($Data.Arguments ?? @())

& $Data.Script @Parameters @Arguments
exit $LastExitCode
