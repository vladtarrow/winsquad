# Agent hooks: make each agent call `winsquad notify` when it needs you.
# Formats checked against the agents' docs (2026-11):
#   Claude Code  .claude/settings.local.json  hooks.Notification / hooks.Stop
#   Codex CLI    -c notify=[...] for this run (project config ignores notify)
#   Gemini CLI   .gemini/settings.json         hooks.Notification / hooks.AfterAgent
#   Copilot CLI  .github/hooks/winsquad.json   hooks.notification / hooks.agentStop
#   Aider        --notifications --notifications-command "<cmd>"

$script:WsHookMarker = 'winsquad.ps1" notify'

function Get-WsNotifyCommand {
    # A command line that works in cmd.exe, PowerShell and Git Bash alike.
    param([string]$Agent, [string]$Task, [string]$Event, [string]$EntryScript)
    if (-not $EntryScript) { $EntryScript = Get-WsEntryScript }
    $p = ConvertTo-WsForwardSlash $EntryScript
    if ($script:WsIsWindows) {
        return ('powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" notify --agent {1} --task {2} --event {3}' -f $p, $Agent, $Task, $Event)
    }
    return ('pwsh -NoLogo -NoProfile -File "{0}" notify --agent {1} --task {2} --event {3}' -f $p, $Agent, $Task, $Event)
}

function Get-WsNotifyArgv {
    param([string]$Agent, [string]$Task, [string]$Event, [string]$EntryScript)
    if (-not $EntryScript) { $EntryScript = Get-WsEntryScript }
    $p = ConvertTo-WsForwardSlash $EntryScript
    if ($script:WsIsWindows) {
        return , @('powershell.exe', '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $p, 'notify', '--agent', $Agent, '--task', $Task, '--event', $Event)
    }
    return , @('pwsh', '-NoLogo', '-NoProfile', '-File', $p, 'notify', '--agent', $Agent, '--task', $Task, '--event', $Event)
}

function Test-WsOwnHookCommand($Command) {
    return ($Command -is [string]) -and ($Command.IndexOf($script:WsHookMarker) -ge 0)
}

function Merge-WsHookGroups {
    # Replace winsquad's own entries in one event's list of matcher groups,
    # keep everything else the user had.
    param($Existing, $Group, [string]$CommandKey = 'command')
    $out = New-Object System.Collections.ArrayList
    foreach ($g in @($Existing)) {
        if ($null -eq $g) { continue }
        $own = $false
        if ($g -is [System.Collections.IDictionary]) {
            if ($g.Contains($CommandKey) -and (Test-WsOwnHookCommand $g[$CommandKey])) { $own = $true }
            if ($g.Contains('powershell') -and (Test-WsOwnHookCommand $g['powershell'])) { $own = $true }
            if ($g.Contains('hooks')) {
                foreach ($h in @($g['hooks'])) {
                    if ($h -is [System.Collections.IDictionary] -and $h.Contains('command') -and (Test-WsOwnHookCommand $h['command'])) { $own = $true }
                }
            }
        }
        if (-not $own) { [void]$out.Add($g) }
    }
    [void]$out.Add($Group)
    return , $out.ToArray()
}

function Get-WsClaudeSettings {
    param($Existing, [string]$Task, [string]$EntryScript)
    $s = [ordered]@{}
    if ($Existing -is [System.Collections.IDictionary]) { $s = $Existing }
    if (-not ($s.Contains('hooks')) -or -not ($s['hooks'] -is [System.Collections.IDictionary])) { $s['hooks'] = [ordered]@{} }
    $map = [ordered]@{ Notification = 'waiting'; Stop = 'done' }
    foreach ($eventName in $map.Keys) {
        $cmd = Get-WsNotifyCommand -Agent 'claude' -Task $Task -Event $map[$eventName] -EntryScript $EntryScript
        $group = [ordered]@{ hooks = @([ordered]@{ type = 'command'; command = $cmd; timeout = 15 }) }
        $current = $null
        if ($s['hooks'].Contains($eventName)) { $current = $s['hooks'][$eventName] }
        $s['hooks'][$eventName] = Merge-WsHookGroups $current $group
    }
    return $s
}

function Get-WsGeminiSettings {
    param($Existing, [string]$Task, [string]$EntryScript)
    $s = [ordered]@{}
    if ($Existing -is [System.Collections.IDictionary]) { $s = $Existing }
    if (-not ($s.Contains('hooks')) -or -not ($s['hooks'] -is [System.Collections.IDictionary])) { $s['hooks'] = [ordered]@{} }
    $map = [ordered]@{ Notification = 'waiting'; AfterAgent = 'done' }
    foreach ($eventName in $map.Keys) {
        $cmd = Get-WsNotifyCommand -Agent 'gemini' -Task $Task -Event $map[$eventName] -EntryScript $EntryScript
        $group = [ordered]@{ hooks = @([ordered]@{ name = 'winsquad-notify'; type = 'command'; command = $cmd; timeout = 15000 }) }
        $current = $null
        if ($s['hooks'].Contains($eventName)) { $current = $s['hooks'][$eventName] }
        $s['hooks'][$eventName] = Merge-WsHookGroups $current $group
    }
    return $s
}

function Get-WsCopilotHooks {
    param([string]$Task, [string]$EntryScript)
    $hooks = [ordered]@{}
    $map = [ordered]@{ notification = 'waiting'; agentStop = 'done' }
    foreach ($eventName in $map.Keys) {
        $win = Get-WsNotifyCommand -Agent 'copilot' -Task $Task -Event $map[$eventName] -EntryScript $EntryScript
        $p = ConvertTo-WsForwardSlash $(if ($EntryScript) { $EntryScript } else { Get-WsEntryScript })
        $sh = 'pwsh -NoLogo -NoProfile -File {0} notify --agent copilot --task {1} --event {2}' -f (ConvertTo-WsShellQuoted $p), $Task, $map[$eventName]
        $hooks[$eventName] = @([ordered]@{ type = 'command'; powershell = $win; bash = $sh; timeoutSec = 15 })
    }
    return [ordered]@{ version = 1; hooks = $hooks }
}

function Get-WsCodexHookArgs {
    param([string]$Task, [string]$EntryScript)
    $argv = Get-WsNotifyArgv -Agent 'codex' -Task $Task -Event 'done' -EntryScript $EntryScript
    $toml = '[' + ((@($argv) | ForEach-Object { ConvertTo-WsTomlString $_ }) -join ',') + ']'
    return , @('-c', ('notify=' + $toml))
}

function Get-WsAiderHookArgs {
    param([string]$Task, [string]$EntryScript)
    $cmd = Get-WsNotifyCommand -Agent 'aider' -Task $Task -Event 'waiting' -EntryScript $EntryScript
    return , @('--notifications', '--notifications-command', $cmd)
}

function Get-WsHookFiles([string]$Kind) {
    # Files a hook kind writes inside the worktree (relative paths).
    switch ($Kind) {
        'claude' { return , @('.claude/settings.local.json') }
        'gemini' { return , @('.gemini/settings.json') }
        'copilot' { return , @('.github/hooks/winsquad.json') }
        default { return , @() }
    }
}

function Install-WsHooks {
    # Writes hook files into the worktree and returns extra agent arguments.
    # Returns @{ args = [string[]]; files = [string[]]; note = [string] }
    param(
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][string]$Worktree,
        [Parameter(Mandatory = $true)][string]$Task,
        [string]$EntryScript,
        [switch]$DryRun
    )
    $result = [ordered]@{ args = @(); files = @(); note = '' }
    switch ($Kind) {
        'codex' {
            $result.args = Get-WsCodexHookArgs -Task $Task -EntryScript $EntryScript
            $result.note = 'codex: notify on finished turns (passed with -c for this run)'
        }
        'aider' {
            $result.args = Get-WsAiderHookArgs -Task $Task -EntryScript $EntryScript
            $result.note = 'aider: --notifications-command'
        }
        { @('claude', 'gemini', 'copilot') -contains $_ } {
            $rel = (Get-WsHookFiles $Kind)[0]
            $full = Join-Path $Worktree ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
            if (-not $DryRun -and (Test-Path -LiteralPath $Worktree) -and (Test-WsTracked $Worktree $rel)) {
                $result.note = "${Kind}: $rel is tracked in git, so winsquad left it alone (no toasts for this task)"
                return $result
            }
            if (-not $DryRun) {
                $existing = $null
                if (Test-Path -LiteralPath $full) {
                    try { $existing = Read-WsJsonFile $full } catch { throw "cannot read ${full}: $($_.Exception.Message)" }
                }
                $content = switch ($Kind) {
                    'claude' { Get-WsClaudeSettings -Existing $existing -Task $Task -EntryScript $EntryScript }
                    'gemini' { Get-WsGeminiSettings -Existing $existing -Task $Task -EntryScript $EntryScript }
                    'copilot' { Get-WsCopilotHooks -Task $Task -EntryScript $EntryScript }
                }
                Write-WsJsonFile $full $content
            }
            $result.files = @($rel)
            $result.note = "${Kind}: hooks in $rel"
        }
        default { }
    }
    return $result
}
