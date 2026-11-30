# Formats the lines of a Conan profile. Each section is either a dictionary of key=value lines or a list of lines.
function ConvertTo-ConanProfile
{
	[CmdletBinding(PositionalBinding=$false)]
	param
	(
		[string[]]$Include=@(),

		[Collections.IDictionary]$Sections=@{}
	)

	foreach ($Profile in $Include)
	{
		Write-Output "include($Profile)"
	}

	foreach ($Section in $Sections.GetEnumerator())
	{
		Write-Output "[$($Section.Key)]"

		if ($Section.Value -is [Collections.IDictionary])
		{
			foreach ($Entry in $Section.Value.GetEnumerator())
			{
				Write-Output "$($Entry.Key)=$($Entry.Value)"
			}
		}
		else
		{
			$Section.Value | Write-Output
		}
	}
}
