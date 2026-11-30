# Test double shaped like the .ps1 shims npm creates for agent CLIs
# (claude.ps1, codex.ps1, gemini.ps1): it forwards $args to a native program.
$py = if ($env:WS_TEST_PYTHON) { $env:WS_TEST_PYTHON } else { 'python' }
& $py (Join-Path $PSScriptRoot 'record-args.py') $args
exit $LASTEXITCODE
