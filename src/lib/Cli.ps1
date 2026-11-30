# Command-line parsing and dispatch.

$script:WsCommands = [ordered]@{
    init      = @{ flags = @('force'); options = @('config'); summary = 'write a starter winsquad.json in this repository' }
    up        = @{ flags = @('dry-run', 'no-hooks'); options = @('config', 'squad', 'only', 'layout', 'terminal', 'window', 'panes'); summary = 'create the worktrees and open one pane per agent' }
    status    = @{ flags = @('json', 'watch'); options = @('config', 'squad', 'interval'); summary = 'branch, changes, state and last activity of every task' }
    diff      = @{ flags = @('stat'); options = @('config', 'squad'); summary = 'show what a task changed (all tasks: --stat summary)' }
    merge     = @{ flags = @('squash', 'commit'); options = @('config', 'squad', 'message'); summary = "merge a task's branch into the current branch" }
    down      = @{ flags = @(); options = @('config', 'squad'); summary = 'stop the agents and close their panes (keeps worktrees)' }
    clean     = @{ flags = @('force', 'branches'); options = @('config', 'squad'); summary = 'remove the worktrees (and with --branches, the branches)' }
    notify    = @{ flags = @('test'); options = @('agent', 'task', 'event', 'message', 'squad'); summary = 'record an agent event and show a toast (used by agent hooks)' }
    doctor    = @{ flags = @(); options = @('config'); summary = 'check git, Windows Terminal, toasts and agent CLIs' }
    install   = @{ flags = @(); options = @(); summary = "put winsquad's bin folder on your user PATH" }
    uninstall = @{ flags = @(); options = @(); summary = 'undo install and remove the toast app id' }
    version   = @{ flags = @(); options = @(); summary = 'print the version' }
    help      = @{ flags = @(); options = @(); summary = 'show help for a command' }
}
$script:WsShortOptions = @{ c = 'config'; m = 'message'; f = 'force'; n = 'dry-run'; h = 'help'; s = 'squad' }

$script:WsHelp = @{
    up     = @'
usage: winsquad up [--dry-run] [--only a,b] [--layout grid|tabs] [--panes N]
                   [--terminal auto|wt|windows|tmux] [--window NAME] [--no-hooks]

Creates a git worktree and branch per task (in <repo>.winsquad\<task>), installs
the agent's notification hooks, and opens one pane per task. With Windows
Terminal you get a grid of up to 4 panes per tab; without it, one PowerShell
window per task. Running it again reopens stopped tasks and skips live ones.

  --dry-run     print the plan and the exact wt.exe command, change nothing
  --only        only these tasks (comma-separated)
  --layout      grid (default) or tabs (one tab per task)
  --panes       panes per tab in grid layout (1-9, default 4)
  --terminal    auto (default), wt, windows (separate windows) or tmux
  --window      Windows Terminal window name (default winsquad-<squad>)
  --no-hooks    do not install notification hooks
'@
    status = @'
usage: winsquad status [--json] [--watch [--interval SECONDS]]

One line per task: state, branch, commits and changed files, last activity.
States: working, needs you (permission or question), your turn (finished a
turn), exited, stopped, not started, missing.
'@
    diff   = @'
usage: winsquad diff [task] [--stat]

With a task: the full diff of the task's worktree against the point where its
branch left the base (committed and uncommitted changes), plus new files.
Without a task: a --stat summary for every task.
'@
    merge  = @'
usage: winsquad merge <task> [--commit [-m MESSAGE]] [--squash]

Merges the task's branch into the branch checked out in the main worktree
(--no-ff, or --squash for one commit). --commit first commits everything the
agent left uncommitted in the task's worktree. The main worktree must have no
uncommitted changes. On conflicts, winsquad stops and leaves them to you.
'@
    down   = @'
usage: winsquad down [task...]

Stops the agents (and their child processes) and closes their panes.
Worktrees and branches stay; `winsquad up` starts the tasks again.
'@
    clean  = @'
usage: winsquad clean [task...] [--branches] [--force]

Removes the tasks' worktrees. Refuses when a task is running or has
uncommitted changes, unless you add --force. --branches also deletes the task
branches (only merged ones, unless --force).
'@
    init   = @'
usage: winsquad init [--force] [--config PATH]

Writes winsquad.json with two example tasks, using agent CLIs found on PATH.
'@
    notify = @'
usage: winsquad notify [--agent NAME] [--task NAME] [--event waiting|done|exit] [--message TEXT] [JSON]
       winsquad notify --test

Agent hooks call this. It reads the hook payload (stdin JSON, or a JSON
argument as Codex sends it), records the event for `winsquad status` and
shows a Windows toast. It always exits 0 and prints nothing.
--test shows a sample toast so you can check that notifications work.
'@
    doctor = @'
usage: winsquad doctor

Checks PowerShell, git, Windows Terminal, toast settings, the agent CLIs your
config uses, and the config itself.
'@
}

function ConvertFrom-WsArguments {
    # Returns @{ command; options = @{}; positionals = [string[]]; errors = [string[]] }
    param([string[]]$Arguments)
    $res = [ordered]@{ command = $null; options = @{}; positionals = @(); errors = @() }
    $list = @($Arguments | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { $res.command = 'help'; return $res }
    $first = [string]$list[0]
    if ($first -eq '--help' -or $first -eq '-h' -or $first -eq '/?') { $res.command = 'help'; return $res }
    if ($first -eq '--version' -or $first -eq '-v') { $res.command = 'version'; return $res }
    $res.command = $first.ToLowerInvariant()
    if (-not $script:WsCommands.Contains($res.command) -and $res.command -ne '__toast') {
        $res.errors += "unknown command '$first' (try: winsquad help)"
        return $res
    }
    $spec = $script:WsCommands[$res.command]
    $flags = @('help')
    $opts = @()
    if ($spec) { $flags += $spec.flags; $opts = $spec.options }
    $pos = New-Object System.Collections.Generic.List[string]
    $i = 1
    $endOfOptions = $false
    while ($i -lt $list.Count) {
        $a = [string]$list[$i]
        $i++
        if ($endOfOptions -or -not $a.StartsWith('-') -or $a -eq '-') { $pos.Add($a); continue }
        if ($a -eq '--') { $endOfOptions = $true; continue }
        $name = $null; $value = $null; $hasValue = $false
        if ($a.StartsWith('--')) {
            $name = $a.Substring(2)
            $eq = $name.IndexOf('=')
            if ($eq -ge 0) { $value = $name.Substring($eq + 1); $name = $name.Substring(0, $eq); $hasValue = $true }
        } else {
            $short = $a.Substring(1)
            if ($script:WsShortOptions.ContainsKey($short)) { $name = $script:WsShortOptions[$short] }
            elseif ($short -match '^\d') { $pos.Add($a); continue }
            else { $name = $short }
        }
        $name = $name.ToLowerInvariant()
        if ($flags -contains $name) {
            if ($hasValue) { $res.options[$name] = @('1', 'true', 'yes') -contains $value.ToLowerInvariant() } else { $res.options[$name] = $true }
            continue
        }
        if ($opts -contains $name) {
            if (-not $hasValue) {
                if ($i -ge $list.Count) { $res.errors += "--$name needs a value"; continue }
                $value = [string]$list[$i]
                $i++
            }
            $res.options[$name] = $value
            continue
        }
        if ($res.command -eq 'notify' -or $res.command -eq '__toast') { continue }  # hooks may add flags we do not know; ignore them
        $res.errors += "unknown option '$a' for '$($res.command)'"
    }
    $res.positionals = $pos.ToArray()
    return $res
}

function Write-WsUsage {
    Write-WsLine ("winsquad {0} - run a squad of coding agents in Windows Terminal panes, each in its own git worktree" -f (Get-WsVersion)) 'Cyan'
    Write-WsLine ''
    Write-WsLine 'usage: winsquad <command> [options]'
    Write-WsLine ''
    foreach ($k in $script:WsCommands.Keys) {
        Write-WsLine ('  {0} {1}' -f $k.PadRight(10), $script:WsCommands[$k].summary)
    }
    Write-WsLine ''
    Write-WsLine 'common options: -c/--config PATH (default <repo>\winsquad.json), -s/--squad NAME'
    Write-WsLine 'help for one command: winsquad help <command>   docs: https://github.com/vladtarrow/winsquad'
}

function Invoke-WinSquad {
    param([string[]]$Arguments)
    $parsed = ConvertFrom-WsArguments $Arguments
    if ($parsed.command -eq 'notify') {
        # Hook entry point: quiet, fast, exit 0 whatever happens.
        if ($parsed.options['help']) { Write-WsLine $script:WsHelp['notify']; return 0 }
        if ($parsed.options['test']) {
            try {
                $ok = Show-WsToast -Title 'winsquad test - notifications work' -Body 'Agents in your squad will show up here when they need you.' -Attribution 'winsquad' -Tag 'test'
                if ($ok) { Write-WsLine 'sent a test toast. If nothing appeared, check Windows Settings > System > Notifications and Focus assist.' 'Green' }
                else { Write-WsLine 'no notification backend available on this system' 'Yellow' }
            } catch { Write-WsLine ('toast failed: ' + $_.Exception.Message) 'Red'; return 1 }
            return 0
        }
        [void](Invoke-WsNotify -Agent $parsed.options['agent'] -Task $parsed.options['task'] -Event $parsed.options['event'] -Message $parsed.options['message'] -Squad $parsed.options['squad'] -Positionals $parsed.positionals)
        return 0
    }
    if ($parsed.command -eq '__toast') {
        try {
            $json = $script:WsUtf8.GetString([Convert]::FromBase64String($parsed.positionals[0]))
            $t = ConvertFrom-WsJson $json
            [void](Show-WsToast -Title $t.title -Body $t.body -Attribution $t.attribution -Tag $t.tag -Group $t.group)
        } catch { }
        return 0
    }
    if ($parsed.errors.Count -gt 0) {
        foreach ($e in $parsed.errors) { Write-WsLine ('winsquad: ' + $e) 'Red' }
        return 2
    }
    $o = $parsed.options
    $p = $parsed.positionals
    if ($o['help'] -and $parsed.command -ne 'help') {
        if ($script:WsHelp.ContainsKey($parsed.command)) { Write-WsLine $script:WsHelp[$parsed.command] } else { Write-WsLine ('winsquad {0}: {1}' -f $parsed.command, $script:WsCommands[$parsed.command].summary) }
        return 0
    }
    try {
        switch ($parsed.command) {
            'help' {
                if ($p.Count -gt 0 -and $script:WsHelp.ContainsKey($p[0])) { Write-WsLine $script:WsHelp[$p[0]] } else { Write-WsUsage }
                return 0
            }
            'version' { Write-WsLine ('winsquad ' + (Get-WsVersion)); return 0 }
            'init' { return (Invoke-WsInit $o) }
            'up' { return (Invoke-WsUp $o) }
            'status' { return (Invoke-WsStatus $o) }
            'diff' { return (Invoke-WsDiff $o $p) }
            'merge' { return (Invoke-WsMerge $o $p) }
            'down' { return (Invoke-WsDown $o $p) }
            'clean' { return (Invoke-WsClean $o $p) }
            'doctor' { return (Invoke-WsDoctor $o) }
            'install' { return (Invoke-WsInstall $o) }
            'uninstall' { return (Invoke-WsUninstall $o) }
        }
    } catch {
        Write-WsLine ('winsquad: ' + $_.Exception.Message) 'Red'
        if ($env:WINSQUAD_DEBUG) { Write-WsLine ($_.ScriptStackTrace) 'DarkGray' }
        return 1
    }
    return 0
}
