function Get-ConanArchitecture
{
	$Architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture

	switch ($Architecture)
	{
		'X86' { return 'x86' }
		'X64' { return 'x86_64' }
		default { throw "Unsupported architecture: '$Architecture'" }
	}
}
