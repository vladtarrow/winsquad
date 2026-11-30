# Runs every tests\*.test.ps1 file.
#   Windows PowerShell:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
#   PowerShell 7:        pwsh -NoProfile -File tests/run.ps1
# Optional: -Filter <text> runs only test files whose name contains it.
param([string]$Filter)

$ErrorActionPreference = 'Stop'
$script:TestRoot = Split-Path -Parent $PSScriptRoot
$env:NO_COLOR = '1'
$env:WINSQUAD_NO_TOAST = '1'
. (Join-Path $PSScriptRoot 'harness.ps1')
foreach ($name in @('Util', 'NativeArgs', 'Config', 'Git', 'Layout', 'State', 'Hooks', 'Notify', 'Pane', 'Commands', 'Cli')) {
    . (Join-Path (Join-Path (Join-Path $script:TestRoot 'src') 'lib') ($name + '.ps1'))
}

$files = Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.test.ps1' | Sort-Object Name
foreach ($f in $files) {
    if ($Filter -and $f.Name -notlike "*$Filter*") { continue }
    Write-Host ("# {0}" -f $f.Name) -ForegroundColor Cyan
    . $f.FullName
}
$failed = Write-TestSummary
if ($failed -gt 0) { exit 1 }
exit 0
