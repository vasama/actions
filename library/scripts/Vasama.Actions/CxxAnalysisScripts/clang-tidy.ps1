function Format-AnalysisExpression($BuildDirectory, $CompileCommand) {
	$ConfigPath = Convert-Path -ErrorAction Stop -LiteralPath "$script:ModuleRoot/Data/clang-tidy.yaml"
	return "clang-tidy --config-file $ConfigPath -p '$BuildDirectory' '$($CompileCommand.file)' 2>&1"
}
