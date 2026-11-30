[NoRunspaceAffinity()]
class ScriptWrapper
{
	hidden [ScriptBlock]$_Script
	hidden [Object[]]$_Arguments

	ScriptWrapper([ScriptBlock]$Script, [Object[]]$Arguments)
	{
		$this._Script = $Script.Ast.GetScriptBlock()
		$this._Arguments = $Arguments
	}

	[Object] Invoke()
	{
		$Arguments = $this._Arguments
		return (& $this._Script @Arguments)
	}
}
