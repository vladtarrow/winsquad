# Runs inside each Windows Terminal pane (or tmux pane / console window):
# sets the task's environment, starts its agent, reports when it exits.
param(
    [Parameter(Mandatory = $true)][string]$SquadDir,
    [Parameter(Mandatory = $true)][string]$Task
)
Import-Module (Join-Path $PSScriptRoot 'WinSquad.psd1') -Force -DisableNameChecking
Start-WinSquadPane -SquadDir $SquadDir -Task $Task
