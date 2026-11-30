@{
    RootModule           = 'WinSquad.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = '5b0d8f3e-6c39-4a52-9b0e-2f6a1d7c4e81'
    Author               = 'Vladyslav Tarasenko'
    Copyright            = '(c) 2026 Vladyslav Tarasenko. MIT License.'
    Description          = 'Run a squad of coding agents in Windows Terminal panes, each in its own git worktree, with a toast when one needs you.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FunctionsToExport    = @('Invoke-WinSquad', 'Start-WinSquadPane')
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags       = @('git', 'worktree', 'windows-terminal', 'coding-agents', 'ai', 'toast', 'tmux')
            LicenseUri = 'https://github.com/vladtarrow/winsquad/blob/main/LICENSE'
            ProjectUri = 'https://github.com/vladtarrow/winsquad'
        }
    }
}
