# winsquad PowerShell module. The CLI entry point is src\winsquad.ps1 (or
# bin\winsquad.cmd); this module only loads the library files.
$lib = Join-Path $PSScriptRoot 'lib'
foreach ($name in @('Util', 'NativeArgs', 'Config', 'Git', 'Layout', 'State', 'Hooks', 'Notify', 'Pane', 'Commands', 'Cli')) {
    . (Join-Path $lib ($name + '.ps1'))
}
Export-ModuleMember -Function 'Invoke-WinSquad', 'Start-WinSquadPane'
