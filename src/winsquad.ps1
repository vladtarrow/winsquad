# winsquad command-line entry point.
# On Windows, run bin\winsquad.cmd instead: it starts this script with
# -ExecutionPolicy Bypass, so the default "Restricted" policy is no problem.
Import-Module (Join-Path $PSScriptRoot 'WinSquad.psd1') -Force -DisableNameChecking
$code = Invoke-WinSquad -Arguments $args
exit $code
