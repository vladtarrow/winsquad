# Squad state lives in <git-common-dir>\winsquad\<squad>\ so it is shared
# by every worktree, never committed, and gone with the repository.
#
#   state.json               squad + task list written by `up`
#   tasks\<task>\launch.json what the pane should run
#   tasks\<task>\pane.json   pid of the pane's PowerShell (written by the pane)
#   tasks\<task>\events.jsonl, last.json   notifications from agent hooks
#   tasks\<task>\stop        flag file written by `down`

function Get-WsStateRoot([string]$CommonDir) {
    return (Join-Path $CommonDir 'winsquad')
}

function Get-WsSquadDir([string]$CommonDir, [string]$Squad) {
    return (Join-Path (Get-WsStateRoot $CommonDir) $Squad)
}

function Get-WsTaskDir([string]$SquadDir, [string]$Task) {
    return (Join-Path (Join-Path $SquadDir 'tasks') $Task)
}

function Get-WsSquadNames([string]$CommonDir) {
    $root = Get-WsStateRoot $CommonDir
    if (-not (Test-Path -LiteralPath $root)) { return , @() }
    $names = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'state.json') } |
        ForEach-Object { $_.Name }
    return , @($names)
}

function Read-WsState([string]$SquadDir) {
    return Read-WsJsonFile (Join-Path $SquadDir 'state.json')
}

function Write-WsState([string]$SquadDir, $State) {
    Write-WsJsonFile (Join-Path $SquadDir 'state.json') $State
}

function Get-WsStateTask($State, [string]$Name) {
    foreach ($t in @($State.tasks)) { if ($t.name -eq $Name) { return $t } }
    return $null
}

function Write-WsEvent {
    param([string]$SquadDir, [string]$Task, $EventRecord)
    $dir = Get-WsTaskDir $SquadDir $Task
    $line = ConvertTo-WsJson $EventRecord -Compress
    Add-WsTextLine (Join-Path $dir 'events.jsonl') $line
    Write-WsJsonFile (Join-Path $dir 'last.json') $EventRecord
}

function Get-WsLastEvent([string]$SquadDir, [string]$Task) {
    return Read-WsJsonFile (Join-Path (Get-WsTaskDir $SquadDir $Task) 'last.json')
}

function Get-WsLastToast([string]$SquadDir, [string]$Task) {
    return Read-WsJsonFile (Join-Path (Get-WsTaskDir $SquadDir $Task) 'last-toast.json')
}

function Get-WsProcessStart([int]$ProcessId) {
    try {
        $p = Get-Process -Id $ProcessId -ErrorAction Stop
        return $p.StartTime.ToUniversalTime()
    } catch { return $null }
}

function Test-WsPaneAlive($PaneRecord) {
    # The pid must exist AND have the recorded start time (pids get reused).
    if (-not $PaneRecord -or -not $PaneRecord.pid) { return $false }
    $start = Get-WsProcessStart ([int]$PaneRecord.pid)
    if (-not $start) { return $false }
    $recorded = ConvertFrom-WsIsoTime $PaneRecord.started
    if (-not $recorded) { return $true }
    return ([Math]::Abs(($start - $recorded).TotalSeconds) -lt 2)
}

function Get-WsPaneRecord([string]$SquadDir, [string]$Task) {
    return Read-WsJsonFile (Join-Path (Get-WsTaskDir $SquadDir $Task) 'pane.json')
}

function Get-WsChildProcessIds([int]$ParentId) {
    $ids = New-Object System.Collections.Generic.List[int]
    if ($script:WsIsWindows) {
        try {
            $procs = Get-CimInstance -ClassName Win32_Process -Filter ("ParentProcessId={0}" -f $ParentId) -ErrorAction Stop
            foreach ($p in @($procs)) { if ($p) { $ids.Add([int]$p.ProcessId) } }
        } catch { }
    } else {
        try {
            $out = & pgrep -P $ParentId 2>$null
            foreach ($l in @($out)) { if ("$l" -match '^\d+$') { $ids.Add([int]$l) } }
        } catch { }
    }
    return , $ids.ToArray()
}

function Stop-WsProcessTree([int]$ProcessId) {
    if ($script:WsIsWindows) {
        $r = Invoke-WsProcess -FilePath 'taskkill.exe' -ArgumentList @('/PID', [string]$ProcessId, '/T', '/F')
        return ($r.ExitCode -eq 0)
    }
    foreach ($c in (Get-WsChildProcessIds $ProcessId)) { Stop-WsProcessTree $c | Out-Null }
    try { Stop-Process -Id $ProcessId -Force -ErrorAction Stop; return $true } catch { return $false }
}

function Find-WsTaskByPath {
    # Which squad/task owns $Path? Used by `notify` when a hook gives no --task.
    param([string]$CommonDir, [string]$Path)
    foreach ($squad in (Get-WsSquadNames $CommonDir)) {
        $dir = Get-WsSquadDir $CommonDir $squad
        $state = Read-WsState $dir
        if (-not $state) { continue }
        foreach ($t in @($state.tasks)) {
            $wt = Get-WsFullPath $t.worktree
            $p = Get-WsFullPath $Path
            $cmp = if ($script:WsIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
            if ([string]::Equals($wt, $p, $cmp) -or $p.StartsWith($wt + [IO.Path]::DirectorySeparatorChar, $cmp)) {
                return [ordered]@{ squad = $squad; squadDir = $dir; task = $t.name }
            }
        }
    }
    return $null
}
