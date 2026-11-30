# TODO: Rename. It is confusing because this one isn't itself a workflow, but rather triggers one.
function Invoke-ConanIndexWorkflow
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[Parameter(Mandatory)]
		[string]$GitHubSourceReference,

		[Parameter(Mandatory)]
		[string]$GitHubIndexRepository,

		[string]$GitHubIndexReference='main',
		[string]$GitHubIndexWorkflow='create-package.yml',

		[string]$PackageName=$null,
		[string]$PackageVersion=$null,
		[string]$PackageBase=$null,

		[Parameter(Mandatory)]
		[string]$ArchiveUrl,

		[Parameter(Mandatory)]
		[string]$ArchiveHash
	)

	if ($PackageName -and $PackageBase)
	{
		throw 'PackageBase may not be specified together with PackageName'
	}

	if (!$PackageName -or !$PackageVersion)
	{
		# Deduce package name and version from the git reference:
		# release/package/name/version

		if (!($GitHubSourceReference -cmatch '^refs/(heads|tags)/release/([^/]+(?:/[^/]+)+?)/([^/]+)$'))
		{
			throw "Invalid release reference: $GitHubSourceReference"
		}

		$MatchName = $Matches[2]
		$MatchVersion = $Matches[3]

		if (!$PackageName)
		{
			$PackageName = $MatchName -replace '/','.'

			if ($PackageBase)
			{
				$PackageName = "$PackageBase.$PackageName"
			}
		}

		if (!$PackageVersion)
		{
			$PackageVersion = $MatchVersion
		}
	}

	gh workflow run $GitHubIndexWorkflow `
		--repo $GitHubIndexRepository `
		--ref $GitHubIndexReference `
		-f "package_name=$PackageName" `
		-f "package_version=$PackageVersion" `
		-f "archive_url=$ArchiveUrl" `
		-f "archive_hash=$ArchiveHash"
}
