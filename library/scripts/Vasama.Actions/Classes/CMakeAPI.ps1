class CMakeAPI
{
	[string]$_API

	CMakeAPI([string]$BuildDirectory)
	{
		if (!(Test-Path -PathType Container -LiteralPath $BuildDirectory))
		{
			throw "The build directory does not exist: '$BuildDirectory'"
		}

		$this._API = "$BuildDirectory/.cmake/api/v1"
	}


	[void] Query([string]$Query)
	{
		New-Item -ItemType File -Force -Path "$($this._API)/query/$Query" | Out-Null
	}

	[PSCustomObject] Get([PSCustomObject]$Object)
	{
		return $this._ReadJson("$($this._API)/reply/$($Object.jsonFile)")
	}

	[PSCustomObject] GetLatest([string]$Query)
	{
		$Index =
			Get-ChildItem -LiteralPath "$($this._API)/reply" -Filter 'index-*.json' |
			Sort-Object Name |
			Select-Object -Last 1

		return $this.Get($this._ReadJson($Index.FullName).reply.$Query)
	}


	[void] QueryCodemodel()
	{
		$this.Query('codemodel-v2')
	}

	[PSCustomObject] GetLatestCodemodel()
	{
		return $this.GetLatest('codemodel-v2')
	}


	[PSCustomObject] _ReadJson([string]$File)
	{
		return Get-Content -Raw -LiteralPath $File | ConvertFrom-Json
	}
}
