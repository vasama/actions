function Find-VisualStudio
{
	$VisualStudio = Get-VisualStudioInstance

	if (!$VisualStudio)
	{
		throw 'No Visual Studio with the C++ tools found'
	}

	return $VisualStudio.installationPath
}
