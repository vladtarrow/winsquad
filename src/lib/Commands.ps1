# The winsquad commands. Each Invoke-Ws* returns a process exit code.

function Get-WsContext {
    param([string]$ConfigPath, [string]$Squad, [switch]$ForUp)
    $repo = Get-WsRepo
    $cfgPath = if ($ConfigPath) { Get-WsFullPath $ConfigPath } else { Join-Path $repo.root $script:WsConfigFileName }
    $config = $null
    if ($ForUp) {
        $config = Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo.root
    } elseif (Test-Path -LiteralPath $cfgPath) {
        try { $config = Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo.root } catch { $config = $null }
    }
    $name = $Squad
    if (-not $name -and $config) { $name = $config.name }
    $names = Get-WsSquadNames $repo.commonDir
    if (-not $ForUp -and $name -and $names -notcontains $name -and -not $Squad -and $names.Count -eq 1) { $name = $names[0] }
    if (-not $name) {
        if ($names.Count -eq 1) { $name = $names[0] }
        elseif ($names.Count -gt 1) { throw "this repository has several squads ($($names -join ', ')); pick one with --squad" }
    }
    $squadDir = $null
    $state = $null
    if ($name) {
        $squadDir = Get-WsSquadDir $repo.commonDir $name
        $state = Read-WsState $squadDir
    }
    if (-not $ForUp -and -not $state) {
        throw "no squad is set up in this repository yet; run 'winsquad up' first"
    }
    return [ordered]@{ repo = $repo; config = $config; name = $name; squadDir = $squadDir; state = $state }
}

function Find-WsWt {
    if ($env:WINSQUAD_WT) { return $env:WINSQUAD_WT }
    if (-not $script:WsIsWindows) { return $null }
    $c = Get-Command 'wt.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    if ($env:LOCALAPPDATA) {
        $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\wt.exe'
        if (Test-Path -LiteralPath $alias) { return $alias }
    }
    return $null
}

function Resolve-WsBackend([string]$Requested) {
    if (-not $Requested) { $Requested = 'auto' }
    switch ($Requested) {
        'wt' {
            $wt = Find-WsWt
            if (-not $wt) { throw 'Windows Terminal (wt.exe) was not found. Install it (Microsoft Store or winget) or use --terminal windows.' }
            return [ordered]@{ name = 'wt'; path = $wt }
        }
        'windows' {
            if (-not $script:WsIsWindows) { throw "--terminal windows only works on Windows" }
            return [ordered]@{ name = 'windows'; path = 'powershell.exe' }
        }
        'tmux' {
            $t = Get-Command tmux -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $t) { throw 'tmux was not found on PATH.' }
            return [ordered]@{ name = 'tmux'; path = $t.Source }
        }
        default {
            if ($script:WsIsWindows) {
                $wt = Find-WsWt
                if ($wt) { return [ordered]@{ name = 'wt'; path = $wt } }
                return [ordered]@{ name = 'windows'; path = 'powershell.exe' }
            }
            $t = Get-Command tmux -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($t) { return [ordered]@{ name = 'tmux'; path = $t.Source } }
            throw 'tmux was not found on PATH (winsquad uses tmux on Linux and macOS).'
        }
    }
}

function Expand-WsPlaceholders([string[]]$Values, [hashtable]$Map) {
    $out = foreach ($v in $Values) {
        $s = $v
        foreach ($k in $Map.Keys) { $s = $s.Replace('{' + $k + '}', [string]$Map[$k]) }
        $s
    }
    return , @($out)
}

function Get-WsRelativeDisplay([string]$Path, [string]$From) {
    try {
        $p = Get-WsFullPath $Path
        $f = (Get-WsFullPath $From) + [IO.Path]::DirectorySeparatorChar
        $parent = (Split-Path -Parent (Get-WsFullPath $From)) + [IO.Path]::DirectorySeparatorChar
        $cmp = if ($script:WsIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
        if ($p.StartsWith($f, $cmp)) { return '.' + [IO.Path]::DirectorySeparatorChar + $p.Substring($f.Length) }
        if ($p.StartsWith($parent, $cmp)) { return '..' + [IO.Path]::DirectorySeparatorChar + $p.Substring($parent.Length) }
        return $p
    } catch { return $Path }
}

function Format-WsTable($Rows, [string[]]$Columns, [string[]]$Headers) {
    $widths = @()
    for ($i = 0; $i -lt $Columns.Count; $i++) {
        $w = $Headers[$i].Length
        foreach ($r in $Rows) { $len = ([string]$r[$Columns[$i]]).Length; if ($len -gt $w) { $w = $len } }
        $widths += $w
    }
    $lines = New-Object System.Collections.Generic.List[string]
    $h = for ($i = 0; $i -lt $Columns.Count; $i++) { $Headers[$i].PadRight($widths[$i]) }
    $lines.Add((($h -join '  ').TrimEnd()))
    foreach ($r in $Rows) {
        $cells = for ($i = 0; $i -lt $Columns.Count; $i++) { ([string]$r[$Columns[$i]]).PadRight($widths[$i]) }
        $lines.Add((($cells -join '  ').TrimEnd()))
    }
    return , $lines.ToArray()
}

# ------------------------------------------------------------------ up

function Invoke-WsUp($Opt) {
    $ctx = Get-WsContext -ConfigPath $Opt['config'] -Squad $Opt['squad'] -ForUp
    $cfg = $ctx.config
    $repo = $ctx.repo
    if ($Opt['layout']) {
        if ($script:WsLayouts -notcontains $Opt['layout']) { throw "--layout must be one of: $($script:WsLayouts -join ', ')" }
        $cfg.layout = $Opt['layout']
    }
    if ($Opt['terminal']) {
        if ($script:WsTerminals -notcontains $Opt['terminal']) { throw "--terminal must be one of: $($script:WsTerminals -join ', ')" }
        $cfg.terminal = $Opt['terminal']
    }
    if ($Opt['window']) { $cfg.window = $Opt['window'] }
    if ($Opt['panes']) {
        $n = 0
        if (-not [int]::TryParse([string]$Opt['panes'], [ref]$n) -or $n -lt 1 -or $n -gt 9) { throw '--panes must be a number from 1 to 9' }
        $cfg.panesPerTab = $n
    }
    $tasks = @($cfg.tasks)
    if ($Opt['only']) {
        $want = @(([string]$Opt['only']) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        foreach ($w in $want) {
            if (-not ($tasks | Where-Object { $_.name -eq $w })) { throw "--only: no task named '$w' in $($cfg.path)" }
        }
        $tasks = @($tasks | Where-Object { $want -contains $_.name })
    }

    $baseRef = $cfg.base
    if (-not $baseRef) { $baseRef = $repo.branch }
    if (-not $baseRef) { $baseRef = 'HEAD' }
    $baseCommit = Resolve-WsCommit $repo.root $baseRef
    if (-not $baseCommit) {
        $head = Resolve-WsCommit $repo.root 'HEAD'
        if (-not $head) { throw 'this repository has no commits yet; make a first commit, then run winsquad up' }
        throw "base '$baseRef' is not a branch or commit in this repository"
    }
    foreach ($t in $tasks) {
        if (-not (Test-WsBranchName $repo.root $t.branch)) { throw "task '$($t.name)': '$($t.branch)' is not a valid branch name" }
        if ($repo.branch -and $t.branch -eq $repo.branch) { throw "task '$($t.name)': branch '$($t.branch)' is checked out in the main worktree; give the task its own branch" }
        if ($t.branch -eq $baseRef) { throw "task '$($t.name)': branch '$($t.branch)' is the base branch; give the task its own branch" }
    }

    $backend = Resolve-WsBackend $cfg.terminal
    $squadDir = $ctx.squadDir
    $root = Get-WsRoot
    $entry = Get-WsEntryScript
    $paneScript = Join-Path (Join-Path $root 'src') 'pane.ps1'
    $noHooks = [bool]$Opt['no-hooks']
    $dry = [bool]$Opt['dry-run']

    $plan = New-Object System.Collections.Generic.List[object]
    foreach ($t in $tasks) {
        $exists = Find-WsWorktree $repo.worktrees $t.worktree
        $alive = Test-WsPaneAlive (Get-WsPaneRecord $squadDir $t.name)
        $action = 'create'
        if ($exists) { $action = 'reuse' } elseif (Test-WsBranchExists $repo.root $t.branch) { $action = 'attach' }
        $plan.Add([ordered]@{ task = $t; action = $action; running = $alive })
    }

    $toLaunch = @($plan | Where-Object { -not $_.running })
    $panes = New-Object System.Collections.Generic.List[object]
    foreach ($p in $toLaunch) {
        $t = $p.task
        $cmd = Get-WsPaneCommand -PaneScript $paneScript -SquadDir $squadDir -Task $t.name -Shell $cfg.shell -NoProfile:$cfg.noProfile
        $panes.Add([ordered]@{ task = $t.name; title = ('{0} - {1}' -f $t.name, $t.agent); dir = $t.worktree; color = $t.color; profile = $t.profile; command = $cmd })
    }

    $headline = "winsquad: squad '{0}', {1} task(s), base {2} ({3})" -f $cfg.name, $tasks.Count, $baseRef, $baseCommit.Substring(0, 7)
    Write-WsLine $headline 'Cyan'
    $rows = foreach ($p in $plan) {
        $t = $p.task
        $what = switch ($p.action) { 'create' { 'new branch + worktree' } 'attach' { 'worktree for existing branch' } default { 'existing worktree' } }
        if ($p.running) { $what = 'already running, skipped' }
        [ordered]@{ task = $t.name; agent = $t.agent; branch = $t.branch; path = (Get-WsRelativeDisplay $t.worktree $repo.root); what = $what }
    }
    foreach ($line in (Format-WsTable @($rows) @('task', 'agent', 'branch', 'path', 'what') @('TASK', 'AGENT', 'BRANCH', 'WORKTREE', 'ACTION'))) { Write-WsLine ('  ' + $line) }

    $launchLine = $null
    $wtArgs = $null
    if ($panes.Count -gt 0) {
        switch ($backend.name) {
            'wt' {
                $wtArgs = New-WsWtArguments -Panes $panes.ToArray() -Window $cfg.window -Layout $cfg.layout -PanesPerTab $cfg.panesPerTab
                $launchLine = 'wt.exe ' + (Join-WsCommandLine $wtArgs)
            }
            'tmux' {
                $session = ('winsquad-' + $cfg.name) -replace '[.:]', '-'
                $tmuxCmds = New-WsTmuxCommands -Panes $panes.ToArray() -Session $session -Layout $cfg.layout -PanesPerTab $cfg.panesPerTab
                $launchLine = (@($tmuxCmds) | ForEach-Object { (@($_) | ForEach-Object { ConvertTo-WsShellQuoted $_ }) -join ' ' }) -join "`n"
            }
            default {
                $launches = New-WsWindowsLaunches -Panes $panes.ToArray()
                $launchLine = (@($launches) | ForEach-Object { 'Start-Process {0} -WorkingDirectory "{1}" -ArgumentList ''{2}''' -f $_.filePath, $_.workingDirectory, $_.arguments }) -join "`n"
            }
        }
    }

    if ($dry) {
        Write-WsLine ''
        Write-WsLine ('dry run: nothing was changed. Terminal: {0}' -f $backend.name) 'Yellow'
        if ($launchLine) { Write-WsLine $launchLine }
        return 0
    }

    if (-not (Test-Path -LiteralPath $squadDir)) { New-Item -ItemType Directory -Force -Path $squadDir | Out-Null }
    $kinds = @($tasks | ForEach-Object { $_.hooks } | Select-Object -Unique)
    $patterns = New-Object System.Collections.Generic.List[string]
    $patterns.Add('/.winsquad/')
    if (-not $noHooks) { foreach ($k in $kinds) { foreach ($f in (Get-WsHookFiles $k)) { $patterns.Add('/' + $f) } } }
    $copyWarnings = New-Object System.Collections.Generic.List[string]
    # Files copied in with "copy" (.env and friends) must never be committed
    # by an agent or by `merge --commit`, so git ignores them in worktrees.
    foreach ($t in $tasks) {
        foreach ($c in @($t.copy)) {
            $rel = ConvertTo-WsForwardSlash ([string]$c)
            while ($rel.StartsWith('./')) { $rel = $rel.Substring(2) }
            $rel = $rel.TrimEnd('/')
            if ($rel -and -not [IO.Path]::IsPathRooted([string]$c) -and $rel -notmatch '(^|/)\.\.(/|$)') {
                # Never exclude anything git tracks: that would hide an agent's
                # edits from status, merge and clean.
                $tracked = Invoke-WsGit -Repo $repo.root -Arguments @('ls-files', '--', $rel) -AllowFail
                if ($tracked.Stdout.Trim()) { $copyWarnings.Add("copy '$c' contains files tracked by git; winsquad copies only missing files there and does not git-exclude it"); continue }
                $pat = '/' + $rel
                if (-not $patterns.Contains($pat)) { $patterns.Add($pat) }
            }
        }
    }
    $old = Read-WsState $squadDir
    if ($old -and $old.Contains('excludes')) { foreach ($e in @($old.excludes)) { if (-not $patterns.Contains($e)) { $patterns.Add($e) } } }
    Add-WsExcludeBlock $repo.commonDir $patterns.ToArray()

    $notes = New-Object System.Collections.Generic.List[string]
    $stateTasks = New-Object System.Collections.Generic.List[object]
    if ($old) {
        foreach ($ot in @($old.tasks)) { if (-not ($tasks | Where-Object { $_.name -eq $ot.name })) { $stateTasks.Add($ot) } }
    }
    foreach ($p in $plan) {
        $t = $p.task
        $taskDir = Get-WsTaskDir $squadDir $t.name
        if (-not $p.running) {
            $wtResult = New-WsWorktree -Repo $repo.root -Path $t.worktree -Branch $t.branch -Base $baseCommit
            foreach ($c in @($t.copy)) {
                $src = Get-WsFullPath $c $repo.root
                $dst = Get-WsFullPath $c $t.worktree
                if ((Test-Path -LiteralPath $src) -and -not (Test-Path -LiteralPath $dst)) {
                    $dstDir = Split-Path -Parent $dst
                    if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
                    Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
                } elseif (-not (Test-Path -LiteralPath $src)) {
                    $notes.Add(("{0}: copy source not found: {1}" -f $t.name, $c))
                }
            }
            $promptPath = $null
            $promptText = $t.prompt
            if ($t.promptFile) { $promptText = Read-WsTextFile $t.promptFile }
            if ($null -ne $promptText -and $promptText.Trim().Length -gt 0) {
                $promptPath = Join-Path (Join-Path $t.worktree '.winsquad') 'prompt.md'
                Write-WsTextFile $promptPath $promptText
            }
            $hookArgs = @()
            $hookNote = 'none'
            if (-not $noHooks -and $t.hooks -ne 'none') {
                $h = Install-WsHooks -Kind $t.hooks -Worktree $t.worktree -Task $t.name -EntryScript $entry
                $hookArgs = @($h.args)
                $hookNote = $h.note
                if ($h.note -match 'left it alone') { $notes.Add($h.note) }
            }
            $map = @{ winsquad = (ConvertTo-WsForwardSlash $root) }
            # (assign first: wrapping a list-returning function in @() nests it)
            $agentArgs = Expand-WsPlaceholders $t.agentArgs $map
            $taskArgs = Expand-WsPlaceholders $t.args $map
            $allArgs = New-Object System.Collections.Generic.List[string]
            foreach ($a in $agentArgs) { $allArgs.Add($a) }
            foreach ($a in $hookArgs) { $allArgs.Add($a) }
            foreach ($a in $taskArgs) { $allArgs.Add($a) }
            $spec = [ordered]@{
                version    = 1
                task       = $t.name
                agent      = $t.agent
                squad      = $cfg.name
                squadDir   = $squadDir
                worktree   = $t.worktree
                branch     = $t.branch
                title      = ('{0} - {1}' -f $t.name, $t.agent)
                command    = Expand-WsPlaceholders $t.command $map
                args       = $allArgs.ToArray()
                promptArgs = @($t.promptArgs)
                promptFile = $promptPath
                hooks      = $t.hooks
                hookNote   = $hookNote
                env        = $t.env
                root       = $root
            }
            Write-WsJsonFile (Join-Path $taskDir 'launch.json') $spec
            $stop = Join-Path $taskDir 'stop'
            if (Test-Path -LiteralPath $stop) { Remove-Item -LiteralPath $stop -Force }
        }
        # Remember whether winsquad created the branch: `clean --branches` deletes only those.
        $created = $false
        $prev = $null
        if ($old) { $prev = Get-WsStateTask $old $t.name }
        if ($prev -and $prev.Contains('createdBranch')) { $created = [bool]$prev.createdBranch }
        if (-not $p.running -and $wtResult -eq 'created') { $created = $true }
        $stateTasks.Add([ordered]@{ name = $t.name; agent = $t.agent; branch = $t.branch; worktree = $t.worktree; hooks = $t.hooks; createdBranch = $created; createdAt = (ConvertTo-WsIsoTime (Get-WsUtcNow)) })
    }
    $state = [ordered]@{
        version  = 1
        squad    = $cfg.name
        repo     = $repo.root
        config   = $cfg.path
        base     = $baseRef
        baseCommit = $baseCommit
        terminal = $backend.name
        window   = $cfg.window
        notify   = [ordered]@{ toast = $cfg.toast; events = @($cfg.events) }
        excludes = $patterns.ToArray()
        tasks    = $stateTasks.ToArray()
        updatedAt = ConvertTo-WsIsoTime (Get-WsUtcNow)
    }
    Write-WsState $squadDir $state

    foreach ($n in $notes) { Write-WsWarn $n }
    foreach ($n in @($copyWarnings | Select-Object -Unique)) { Write-WsWarn $n }
    if ($panes.Count -eq 0) {
        Write-WsLine 'every task is already running; nothing to open.' 'Yellow'
        return 0
    }
    if ($env:WINSQUAD_NO_LAUNCH) {
        # Test hook: everything except opening the terminal.
        Write-WsLine ('not launching (WINSQUAD_NO_LAUNCH is set): ' + $launchLine)
        return 0
    }
    switch ($backend.name) {
        'wt' {
            Start-Process -FilePath $backend.path -ArgumentList (Join-WsCommandLine $wtArgs) | Out-Null
            $tabs = if ($cfg.layout -eq 'tabs') { $panes.Count } else { [int][Math]::Ceiling($panes.Count / $cfg.panesPerTab) }
            Write-WsLine ("opened {0} pane(s) in {1} tab(s) of Windows Terminal window '{2}'" -f $panes.Count, $tabs, $cfg.window) 'Green'
        }
        'tmux' {
            foreach ($c in $tmuxCmds) {
                $r = Invoke-WsProcess -FilePath $c[0] -ArgumentList @($c | Select-Object -Skip 1)
                if ($r.ExitCode -ne 0) { throw ("{0} failed: {1}" -f ($c -join ' '), ($r.Stderr + $r.Stdout).Trim()) }
            }
            Write-WsLine ("started tmux session '{0}'" -f $session) 'Green'
            $interactive = $true
            try { $interactive = -not [Console]::IsOutputRedirected } catch { }
            if ($interactive) {
                if ($env:TMUX) { & $backend.path switch-client -t $session } else { & $backend.path attach-session -t $session }
            } else { Write-WsLine ("attach with: tmux attach -t {0}" -f $session) }
        }
        default {
            foreach ($l in $launches) {
                Start-Process -FilePath $l.filePath -ArgumentList $l.arguments -WorkingDirectory $l.workingDirectory | Out-Null
            }
            Write-WsLine ("opened {0} PowerShell window(s) (Windows Terminal not found)" -f $panes.Count) 'Green'
        }
    }
    Write-WsLine 'next: winsquad status   winsquad diff <task>   winsquad merge <task>   winsquad down'
    return 0
}

# -------------------------------------------------------------- status

function Get-WsTaskState {
    # Pure: one word for what a task is doing.
    param([bool]$WorktreeExists, $PaneRecord, [bool]$Alive, $LastEvent, $LastChange)
    if (-not $WorktreeExists) { return 'missing' }
    if (-not $PaneRecord) { return 'not started' }
    if (-not $Alive) { return 'stopped' }
    if (-not $LastEvent) { return 'working' }
    $k = $LastEvent.kind
    $t = ConvertFrom-WsIsoTime $LastEvent.time
    $changedSince = ($LastChange -and $t -and $LastChange -gt $t.AddSeconds(2))
    switch ($k) {
        'exit' { return 'exited' }
        'waiting' { if ($changedSince) { return 'working' } return 'needs you' }
        'done' { if ($changedSince) { return 'working' } return 'your turn' }
        default { return 'working' }
    }
}

function Get-WsStatusRows($Ctx) {
    $state = $Ctx.state
    $now = Get-WsUtcNow
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($t in @($state.tasks)) {
        $git = Get-WsTaskGitInfo -Worktree $t.worktree -Base $state.base
        $pane = Get-WsPaneRecord $Ctx.squadDir $t.name
        $alive = Test-WsPaneAlive $pane
        $last = Get-WsLastEvent $Ctx.squadDir $t.name
        $st = Get-WsTaskState -WorktreeExists $git.exists -PaneRecord $pane -Alive $alive -LastEvent $last -LastChange $git.lastChange
        if ($st -eq 'exited' -and $last.title -match 'code (-?\d+)') { $st = "exited ($($Matches[1]))" }
        $changes = @()
        if ($git.ahead -gt 0) { $changes += ('{0} commit{1}' -f $git.ahead, $(if ($git.ahead -eq 1) { '' } else { 's' })) }
        $files = 0
        if ($git.shortstat -match '(\d+) files? changed') { $files = [int]$Matches[1] }
        if ($files -gt 0) { $changes += ('{0} file{1} changed' -f $files, $(if ($files -eq 1) { '' } else { 's' })) }
        if ($git.untracked -gt 0) { $changes += ('{0} new' -f $git.untracked) }
        $changeText = if ($changes.Count) { $changes -join ', ' } else { 'no changes' }
        if (-not $git.exists) { $changeText = '-' }
        # Last activity: newest of hook event, commit, file change.
        $act = $null; $actText = ''
        $evTime = if ($last) { ConvertFrom-WsIsoTime $last.time } else { $null }
        if ($evTime) { $act = $evTime; $actText = $last.message }
        if ($git.lastCommit -and (-not $act -or $git.lastCommit -gt $act)) { $act = $git.lastCommit; $actText = 'commit' }
        if ($git.lastChange -and (-not $act -or $git.lastChange -gt $act)) { $act = $git.lastChange; $actText = 'edited files' }
        $activity = '-'
        if ($act) {
            $activity = (Format-WsAge ($now - $act)) + ' ago'
            if ($actText) { $activity += ': ' + (Get-WsFirstLine $actText 60) }
        }
        $rows.Add([ordered]@{
            task       = $t.name
            agent      = $t.agent
            state      = $st
            branch     = $t.branch
            changes    = $changeText
            activity   = $activity
            worktree   = $t.worktree
            ahead      = $git.ahead
            behind     = $git.behind
            dirty      = $git.dirty
            untracked  = $git.untracked
            lastEvent  = $last
            paneAlive  = $alive
        })
    }
    return , $rows.ToArray()
}

function Write-WsStatusTable($Ctx, $Rows) {
    Write-WsLine ("squad '{0}'  base {1}  terminal {2}" -f $Ctx.name, $Ctx.state.base, $Ctx.state.terminal) 'Cyan'
    $lines = Format-WsTable $Rows @('task', 'agent', 'state', 'branch', 'changes', 'activity') @('TASK', 'AGENT', 'STATE', 'BRANCH', 'CHANGES', 'LAST ACTIVITY')
    Write-WsLine $lines[0]
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $st = $Rows[$i - 1].state
        $color = $null
        if ($st -eq 'needs you' -or $st -eq 'your turn') { $color = 'Yellow' }
        elseif ($st -eq 'working') { $color = 'Green' }
        elseif ($st -like 'exited*' -or $st -eq 'stopped' -or $st -eq 'missing') { $color = 'DarkGray' }
        Write-WsLine $lines[$i] $color
    }
}

function Invoke-WsStatus($Opt) {
    $ctx = Get-WsContext -ConfigPath $Opt['config'] -Squad $Opt['squad']
    if ($Opt['json']) {
        $rows = Get-WsStatusRows $ctx
        $out = [ordered]@{ squad = $ctx.name; base = $ctx.state.base; terminal = $ctx.state.terminal; tasks = $rows }
        $bytes = $script:WsUtf8.GetBytes((ConvertTo-WsJson $out) + "`n")
        $stdout = [Console]::OpenStandardOutput()
        $stdout.Write($bytes, 0, $bytes.Length)
        $stdout.Flush()
        return 0
    }
    if ($Opt['watch']) {
        $interval = 3
        if ($Opt['interval']) { [void][int]::TryParse([string]$Opt['interval'], [ref]$interval); if ($interval -lt 1) { $interval = 1 } }
        while ($true) {
            $ctx.state = Read-WsState $ctx.squadDir
            $rows = Get-WsStatusRows $ctx
            Clear-Host
            Write-WsStatusTable $ctx $rows
            Write-WsLine ''
            Write-WsLine ("refreshing every {0}s - Ctrl+C to stop - {1}" -f $interval, (Get-Date).ToString('HH:mm:ss')) 'DarkGray'
            Start-Sleep -Seconds $interval
        }
    }
    $rows = Get-WsStatusRows $ctx
    Write-WsStatusTable $ctx $rows
    return 0
}

# ---------------------------------------------------------------- diff

function Select-WsTasks($Ctx, [string[]]$Names) {
    # Named tasks, or all of them. Always a real list (no one-item unrolling).
    $list = New-Object System.Collections.Generic.List[object]
    if (@($Names).Count -gt 0) { foreach ($n in $Names) { $list.Add((Get-WsTaskOrThrow $Ctx $n)) } }
    else { foreach ($t in @($Ctx.state.tasks)) { $list.Add($t) } }
    return , $list.ToArray()
}

function Get-WsTaskOrThrow($Ctx, [string]$Name) {
    if (-not $Name) { throw 'name a task, for example: winsquad diff api' }
    $t = Get-WsStateTask $Ctx.state $Name
    if (-not $t) { throw "no task '$Name' in squad '$($Ctx.name)' (tasks: $((@($Ctx.state.tasks) | ForEach-Object { $_.name }) -join ', '))" }
    return $t
}

function Get-WsMergeBase($Ctx, $Task) {
    $mb = Invoke-WsGit -Repo $Task.worktree -Arguments @('merge-base', $Ctx.state.base, 'HEAD') -AllowFail
    if ($mb.ExitCode -eq 0) { return $mb.Stdout.Trim() }
    return $Ctx.state.baseCommit
}

function Invoke-WsDiff($Opt, [string[]]$Positionals) {
    $ctx = Get-WsContext -ConfigPath $Opt['config'] -Squad $Opt['squad']
    $names = @($Positionals)
    $stat = [bool]$Opt['stat']
    if ($names.Count -eq 0) {
        $stat = $true
        $names = @($ctx.state.tasks | ForEach-Object { $_.name })
    }
    foreach ($n in $names) {
        $t = Get-WsTaskOrThrow $ctx $n
        if (-not (Test-Path -LiteralPath $t.worktree)) { Write-WsWarn "$($t.name): worktree is missing ($($t.worktree))"; continue }
        $mb = Get-WsMergeBase $ctx $t
        if ($stat) {
            Write-WsLine ("== {0} ({1}) vs {2}" -f $t.name, $t.branch, $ctx.state.base) 'Cyan'
            $r = Invoke-WsGit -Repo $t.worktree -Arguments @('-c', 'core.quotepath=false', 'diff', '--stat', $mb) -AllowFail
            $text = $r.Stdout.TrimEnd()
            if ($text) { Write-WsLine $text } else { Write-WsLine '   no changes to tracked files' }
        } else {
            & git -C $t.worktree -c core.quotepath=false diff $mb
        }
        $u = Invoke-WsGit -Repo $t.worktree -Arguments @('-c', 'core.quotepath=false', 'ls-files', '--others', '--exclude-standard') -AllowFail
        $new = Get-WsGitLines $u.Stdout
        if ($new.Count -gt 0) {
            Write-WsLine ('   new files (not in git yet): ' + ($new -join ', ')) 'Yellow'
        }
    }
    return 0
}

# --------------------------------------------------------------- merge

function Invoke-WsMerge($Opt, [string[]]$Positionals) {
    $ctx = Get-WsContext -ConfigPath $Opt['config'] -Squad $Opt['squad']
    if (@($Positionals).Count -ne 1) { throw 'usage: winsquad merge <task> [--commit] [-m message] [--squash]' }
    $t = Get-WsTaskOrThrow $ctx $Positionals[0]
    $repo = $ctx.repo
    if (-not (Test-Path -LiteralPath $t.worktree)) { throw "worktree is missing: $($t.worktree)" }
    $status = Get-WsPorcelainStatus $t.worktree
    if ($null -eq $status) { throw "git status failed in $($t.worktree)" }
    if ($status.Count -gt 0) {
        if (-not $Opt['commit']) {
            throw ("task '{0}' has {1} uncommitted change(s) in {2}. Commit them there, or run: winsquad merge {0} --commit" -f $t.name, $status.Count, $t.worktree)
        }
        $msg = $Opt['message']
        if (-not $msg) { $msg = "winsquad: work from task $($t.name)" }
        Invoke-WsGit -Repo $t.worktree -Arguments @('add', '-A') | Out-Null
        Invoke-WsGit -Repo $t.worktree -Arguments @('commit', '-m', $msg) | Out-Null
        Write-WsLine ("committed {0} change(s) on {1}" -f $status.Count, $t.branch)
    }
    $c = Invoke-WsGit -Repo $repo.root -Arguments @('rev-list', '--count', ($ctx.state.base + '..' + $t.branch)) -AllowFail
    $ahead = 0
    if ($c.ExitCode -eq 0) { [void][int]::TryParse($c.Stdout.Trim(), [ref]$ahead) }
    $current = Invoke-WsGit -Repo $repo.root -Arguments @('symbolic-ref', '--short', '-q', 'HEAD') -AllowFail
    if ($current.ExitCode -ne 0) { throw "the main worktree ($($repo.root)) is on a detached HEAD; check out the branch to merge into" }
    $into = $current.Stdout.Trim()
    $c2 = Invoke-WsGit -Repo $repo.root -Arguments @('rev-list', '--count', ($into + '..' + $t.branch)) -AllowFail
    if ($c2.ExitCode -eq 0) { [void][int]::TryParse($c2.Stdout.Trim(), [ref]$ahead) }
    if ($ahead -eq 0) { Write-WsLine ("nothing to merge: {0} has no commits that {1} lacks" -f $t.branch, $into); return 0 }
    $mainDirty = Invoke-WsGit -Repo $repo.root -Arguments @('status', '--porcelain', '--untracked-files=no')
    if ($mainDirty.Stdout.Trim()) { throw "the main worktree ($($repo.root)) has uncommitted changes; commit or stash them first" }
    if ($Opt['squash']) {
        $r = Invoke-WsGit -Repo $repo.root -Arguments @('merge', '--squash', $t.branch) -AllowFail
        if ($r.ExitCode -eq 0) {
            $r = Invoke-WsGit -Repo $repo.root -Arguments @('commit', '-m', ("{0}: squashed changes from {1}" -f $t.name, $t.branch)) -AllowFail
        }
    } else {
        $r = Invoke-WsGit -Repo $repo.root -Arguments @('merge', '--no-ff', '-m', ("Merge winsquad task '{0}' ({1})" -f $t.name, $t.branch), $t.branch) -AllowFail
    }
    if ($r.ExitCode -ne 0) {
        Write-WsLine (($r.Stdout + $r.Stderr).Trim())
        if (($r.Stdout + $r.Stderr) -match 'nothing to commit') { Write-WsLine 'nothing to merge: the squashed changes are already on this branch'; return 0 }
        Write-WsLine ("merge stopped. Resolve the conflicts in {0} and commit, or run: git merge --abort" -f $repo.root) 'Red'
        return 1
    }
    $log = Invoke-WsGit -Repo $repo.root -Arguments @('log', '-1', '--oneline') -AllowFail
    Write-WsLine ("merged {0} ({1} commit(s)) into {2}: {3}" -f $t.branch, $ahead, $into, $log.Stdout.Trim()) 'Green'
    return 0
}

# ---------------------------------------------------------------- down

function Get-WsAgentProcessIds([int]$PanePid) {
    # Children of the pane's PowerShell, minus its console host.
    $ids = New-Object System.Collections.Generic.List[int]
    if ($script:WsIsWindows) {
        try {
            $procs = Get-CimInstance -ClassName Win32_Process -Filter ("ParentProcessId={0}" -f $PanePid) -ErrorAction Stop
            foreach ($p in @($procs)) {
                if (-not $p) { continue }
                if (@('conhost.exe', 'openconsole.exe') -contains ([string]$p.Name).ToLowerInvariant()) { continue }
                $ids.Add([int]$p.ProcessId)
            }
        } catch { }
    } else {
        foreach ($c in (Get-WsChildProcessIds $PanePid)) { $ids.Add($c) }
    }
    return , $ids.ToArray()
}

function Stop-WsTasks($Ctx, $Tasks) {
    # Stops several panes at once. Returns @{ <task> = 'stopped' | 'not running' }.
    $result = [ordered]@{}
    $waiting = New-Object System.Collections.Generic.List[object]
    foreach ($t in @($Tasks)) {
        $pane = Get-WsPaneRecord $Ctx.squadDir $t.name
        if (-not (Test-WsPaneAlive $pane)) { $result[$t.name] = 'not running'; continue }
        $taskDir = Get-WsTaskDir $Ctx.squadDir $t.name
        Write-WsTextFile (Join-Path $taskDir 'stop') (ConvertTo-WsIsoTime (Get-WsUtcNow))
        $agents = Get-WsAgentProcessIds ([int]$pane.pid)
        foreach ($id in $agents) { [void](Stop-WsProcessTree $id) }
        if ($agents.Count -gt 0) {
            # pane.ps1 sees the stop flag once the agent is gone and exits
            # with 0, which lets Windows Terminal close the pane.
            $waiting.Add([ordered]@{ task = $t; pane = $pane })
        } else {
            # Nothing to wait for (an in-process agent or an idle shell).
            [void](Stop-WsProcessTree ([int]$pane.pid))
        }
        $result[$t.name] = 'stopped'
    }
    $deadline = (Get-Date).AddSeconds(6)
    while ($waiting.Count -gt 0 -and (Get-Date) -lt $deadline) {
        $alive = @($waiting | Where-Object { Test-WsPaneAlive $_.pane })
        if ($alive.Count -eq 0) { break }
        Start-Sleep -Milliseconds 200
    }
    foreach ($w in $waiting) { if (Test-WsPaneAlive $w.pane) { [void](Stop-WsProcessTree ([int]$w.pane.pid)) } }
    foreach ($t in @($Tasks)) {
        if ($result[$t.name] -ne 'stopped') { continue }
        Write-WsEvent -SquadDir $Ctx.squadDir -Task $t.name -EventRecord ([ordered]@{ time = (ConvertTo-WsIsoTime (Get-WsUtcNow)); task = $t.name; agent = $t.agent; kind = 'info'; title = 'stopped'; message = 'stopped by winsquad down'; source = 'down' })
    }
    return $result
}

function Invoke-WsDown($Opt, [string[]]$Positionals) {
    $ctx = Get-WsContext -ConfigPath $Opt['config'] -Squad $Opt['squad']
    $tasks = Select-WsTasks $ctx $Positionals
    $result = Stop-WsTasks $ctx $tasks
    foreach ($t in $tasks) { Write-WsLine ('  {0}: {1}' -f $t.name, $result[$t.name]) }
    Write-WsLine 'worktrees and branches are kept. Remove them with: winsquad clean'
    return 0
}

# --------------------------------------------------------------- clean

function Invoke-WsClean($Opt, [string[]]$Positionals) {
    $ctx = Get-WsContext -ConfigPath $Opt['config'] -Squad $Opt['squad']
    $repo = $ctx.repo
    $force = [bool]$Opt['force']
    $tasks = Select-WsTasks $ctx $Positionals
    $removed = New-Object System.Collections.Generic.List[string]
    $failed = 0
    foreach ($t in $tasks) {
        $pane = Get-WsPaneRecord $ctx.squadDir $t.name
        if (Test-WsPaneAlive $pane) {
            if (-not $force) { Write-WsWarn "$($t.name): still running; run 'winsquad down' first (or add --force)"; $failed++; continue }
            [void](Stop-WsTasks $ctx @($t))
        }
        if (Test-Path -LiteralPath $t.worktree) {
            $status = Get-WsPorcelainStatus $t.worktree
            if ($null -eq $status) { $status = @('?? (git status failed)') }
            if ($status.Count -gt 0 -and -not $force) {
                Write-WsWarn ("{0}: {1} uncommitted change(s) in {2}; merge or commit them first, or add --force to discard them" -f $t.name, $status.Count, $t.worktree)
                $failed++
                continue
            }
            # Our own files are git-excluded; remove them so git sees a clean tree.
            $own = New-Object System.Collections.Generic.List[string]
            $own.Add('.winsquad')
            foreach ($f in (Get-WsHookFiles $t.hooks)) { $own.Add($f) }
            foreach ($f in $own) {
                $full = Join-Path $t.worktree ($f -replace '/', [IO.Path]::DirectorySeparatorChar)
                if ((Test-Path -LiteralPath $full) -and -not (Test-WsTracked $t.worktree $f)) { Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue }
            }
            $args2 = @('worktree', 'remove')
            if ($force) { $args2 += '--force' }
            $args2 += $t.worktree
            $r = Invoke-WsGit -Repo $repo.root -Arguments $args2 -AllowFail
            if ($r.ExitCode -ne 0) {
                Write-WsWarn ("{0}: git worktree remove failed: {1}" -f $t.name, ($r.Stderr + $r.Stdout).Trim())
                $failed++
                continue
            }
        }
        if ($Opt['branches'] -and -not ($t.Contains('createdBranch') -and $t.createdBranch)) {
            Write-WsWarn ("{0}: kept branch {1} (winsquad did not create it)" -f $t.name, $t.branch)
        } elseif ($Opt['branches']) {
            $flag = if ($force) { '-D' } else { '-d' }
            $b = Invoke-WsGit -Repo $repo.root -Arguments @('branch', $flag, $t.branch) -AllowFail
            if ($b.ExitCode -ne 0) { Write-WsWarn ("{0}: kept branch {1} (not merged; use --force to delete it)" -f $t.name, $t.branch) }
        }
        $taskDir = Get-WsTaskDir $ctx.squadDir $t.name
        if (Test-Path -LiteralPath $taskDir) { Remove-Item -LiteralPath $taskDir -Recurse -Force -ErrorAction SilentlyContinue }
        $removed.Add($t.name)
        Write-WsLine ('  {0}: removed' -f $t.name)
    }
    [void](Invoke-WsGit -Repo $repo.root -Arguments @('worktree', 'prune') -AllowFail)
    if ($removed.Count -gt 0) { Remove-WsToasts $ctx.name $removed.ToArray() }
    $left = @($ctx.state.tasks | Where-Object { $removed -notcontains $_.name })
    if ($left.Count -eq 0) {
        Remove-Item -LiteralPath $ctx.squadDir -Recurse -Force -ErrorAction SilentlyContinue
        if ((Get-WsSquadNames $repo.commonDir).Count -eq 0) {
            Remove-WsExcludeBlock $repo.commonDir
            $sr = Get-WsStateRoot $repo.commonDir
            if ((Test-Path -LiteralPath $sr) -and -not (Get-ChildItem -LiteralPath $sr -Force)) { Remove-Item -LiteralPath $sr -Force }
        }
        foreach ($wr in @($tasks | ForEach-Object { Split-Path -Parent $_.worktree } | Select-Object -Unique)) {
            if ($wr -and (Test-Path -LiteralPath $wr) -and -not (Get-ChildItem -LiteralPath $wr -Force)) { Remove-Item -LiteralPath $wr -Force -ErrorAction SilentlyContinue }
        }
        Write-WsLine ("squad '{0}' cleaned up" -f $ctx.name)
    } else {
        $ctx.state.tasks = $left
        Write-WsState $ctx.squadDir $ctx.state
    }
    if ($failed -gt 0) { return 1 }
    return 0
}

# --------------------------------------------------------- init/doctor

function Get-WsInstalledAgents {
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($name in $script:WsAgentPresets.Keys) {
        $cmd = @($script:WsAgentPresets[$name].command)
        if ($cmd.Count -eq 0 -or $cmd[0] -like '{winsquad}*') { continue }
        if (Get-Command $cmd[0] -ErrorAction SilentlyContinue) { $found.Add($name) }
    }
    return , $found.ToArray()
}

function Invoke-WsInit($Opt) {
    $repo = Get-WsRepo
    $path = if ($Opt['config']) { Get-WsFullPath $Opt['config'] } else { Join-Path $repo.root $script:WsConfigFileName }
    if ((Test-Path -LiteralPath $path) -and -not $Opt['force']) { throw "$path already exists (use --force to overwrite)" }
    $agents = Get-WsInstalledAgents
    $name = (Split-Path -Leaf $repo.root) -replace '[^A-Za-z0-9._-]', '-'
    Write-WsTextFile $path (New-WsConfigTemplate $name $agents)
    $which = if ($agents.Count) { 'found on PATH: ' + ($agents -join ', ') } else { 'no agent CLI found on PATH, so the example uses claude and codex' }
    Write-WsLine ("wrote {0} ({1})" -f $path, $which) 'Green'
    Write-WsLine 'edit the tasks, then run: winsquad up'
    return 0
}

function Invoke-WsDoctor($Opt) {
    $ok = 0; $bad = 0
    $line = {
        param([bool]$Good, [string]$Text)
        if ($Good) { Write-WsLine ('[ok] ' + $Text) 'Green' } else { Write-WsLine ('[!!] ' + $Text) 'Yellow' }
    }
    Write-WsLine ("winsquad {0} doctor" -f (Get-WsVersion)) 'Cyan'
    & $line $true ("PowerShell {0} ({1})" -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition)
    $gv = Get-WsGitVersion
    if ($gv) { & $line ($gv -ge [Version]'2.17.0') ("git {0} (worktrees need 2.17 or newer)" -f $gv) } else { & $line $false 'git not found on PATH' }
    if ($script:WsIsWindows) {
        $wt = Find-WsWt
        if ($wt) { & $line $true "Windows Terminal: $wt" } else { & $line $false 'Windows Terminal (wt.exe) not found: winsquad will open one PowerShell window per task instead' }
        $setting = Get-WsToastSetting
        if ($setting -eq 'Enabled') { & $line $true "toasts enabled (app id 'winsquad')" }
        elseif ($setting) { & $line $false "toasts are $setting in Windows settings" }
        else { & $line $false 'could not query toast settings (needs Windows PowerShell 5.1)' }
    } else {
        $tm = Get-Command tmux -ErrorAction SilentlyContinue
        & $line ([bool]$tm) $(if ($tm) { 'tmux: ' + $tm.Source } else { 'tmux not found' })
        $ns = Get-Command notify-send -ErrorAction SilentlyContinue
        & $line ([bool]$ns) $(if ($ns) { 'notify-send found' } else { 'notify-send not found: no desktop notifications' })
    }
    $agents = Get-WsInstalledAgents
    & $line ($agents.Count -gt 0) ('agent CLIs on PATH: ' + $(if ($agents.Count) { $agents -join ', ' } else { 'none' }))
    try {
        $repo = Get-WsRepo
        & $line $true ("repository: {0} (branch {1})" -f $repo.root, $(if ($repo.branch) { $repo.branch } else { 'detached' }))
        $cfgPath = if ($Opt['config']) { Get-WsFullPath $Opt['config'] } else { Join-Path $repo.root $script:WsConfigFileName }
        if (Test-Path -LiteralPath $cfgPath) {
            try {
                $cfg = Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo.root
                & $line $true ("config: {0} ({1} task(s))" -f $cfgPath, $cfg.tasks.Count)
                foreach ($t in $cfg.tasks) {
                    if ($t.command.Count -eq 0) { continue }
                    $exe = $t.command[0]
                    if ($exe -like '{winsquad}*') { continue }
                    $found = Get-Command $exe -ErrorAction SilentlyContinue
                    & $line ([bool]$found) ("task {0}: {1} {2}" -f $t.name, $exe, $(if ($found) { 'found' } else { 'NOT found on PATH' }))
                }
            } catch { & $line $false $_.Exception.Message }
        } else { & $line $false "no $script:WsConfigFileName yet (run: winsquad init)" }
    } catch { & $line $false 'not inside a git repository' }
    return 0
}

# ---------------------------------------------------- install/uninstall

function Get-WsUserPathRaw {
    # The raw user PATH, %VARS% unexpanded, so writing it back loses nothing.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    try { return [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $key.Close() }
}

function Set-WsUserPathRaw([string]$Value) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try { $key.SetValue('Path', $Value, [Microsoft.Win32.RegistryValueKind]::ExpandString) } finally { $key.Close() }
    # Setting and clearing a dummy variable broadcasts the change to Explorer.
    $dummy = 'winsquad_' + [Guid]::NewGuid().ToString('N')
    [Environment]::SetEnvironmentVariable($dummy, '1', 'User')
    [Environment]::SetEnvironmentVariable($dummy, $null, 'User')
}

function Test-WsPathEntry([string]$Entry, [string]$Dir) {
    try { return Test-WsSamePath ([Environment]::ExpandEnvironmentVariables($Entry.Trim('"'))) $Dir } catch { return $false }
}

function Invoke-WsInstall($Opt) {
    $bin = Join-Path (Get-WsRoot) 'bin'
    if (-not $script:WsIsWindows) {
        Write-WsLine "add this line to your shell profile:  export PATH=`"$bin`:`$PATH`""
        return 0
    }
    $userPath = Get-WsUserPathRaw
    $parts = @($userPath -split ';' | Where-Object { $_ })
    if ($parts | Where-Object { Test-WsPathEntry $_ $bin }) {
        Write-WsLine "$bin is already on your user PATH"
        return 0
    }
    Set-WsUserPathRaw ((@($parts) + $bin) -join ';')
    Write-WsLine "added $bin to your user PATH. Open a new terminal, then run: winsquad doctor" 'Green'
    return 0
}

function Invoke-WsUninstall($Opt) {
    if ($script:WsIsWindows) {
        $bin = Join-Path (Get-WsRoot) 'bin'
        $userPath = Get-WsUserPathRaw
        if ($userPath) {
            $parts = @($userPath -split ';' | Where-Object { $_ -and -not (Test-WsPathEntry $_ $bin) })
            $new = $parts -join ';'
            if ($new -ne $userPath.TrimEnd(';')) { Set-WsUserPathRaw $new; Write-WsLine "removed $bin from your user PATH" }
        }
        $key = 'HKCU:\Software\Classes\AppUserModelId\' + $script:WsAppId
        if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key -Recurse -Force; Write-WsLine "removed the toast app id ($key)" }
    }
    Write-WsLine 'winsquad keeps nothing else outside your repositories. Delete this folder to finish.'
    return 0
}
