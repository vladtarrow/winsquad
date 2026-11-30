# Integration tests: real git repositories, the real CLI in a child
# PowerShell, and pane.ps1 starting a native stand-in agent (Python).

$script:Py = $null
foreach ($c in @('python3', 'python')) {
    $cmd = Get-Command $c -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notmatch 'WindowsApps' } | Select-Object -First 1
    if ($cmd) { $script:Py = $cmd.Source; break }
}
$script:NoPy = if ($script:Py) { '' } else { 'python not found' }
$script:Fixtures = Join-Path $PSScriptRoot 'fixtures'

function Get-TestPwsh {
    if ($script:TestIsDesktop) { return 'powershell.exe' }
    if ($script:TestIsWindows) { return 'pwsh.exe' }
    return 'pwsh'
}

function Get-TestPwshPrefix {
    $pre = @('-NoLogo', '-NoProfile')
    if ($script:TestIsWindows) { $pre += @('-ExecutionPolicy', 'Bypass') }
    return , $pre
}

function Invoke-TestPane([string]$SquadDir, [string]$Task, [hashtable]$Environment) {
    $pane = Join-Path (Join-Path $script:TestRoot 'src') 'pane.ps1'
    $envs = @{ NO_COLOR = '1'; WINSQUAD_NO_TOAST = '1' }
    if ($Environment) { foreach ($k in $Environment.Keys) { $envs[$k] = $Environment[$k] } }
    $pre = Get-TestPwshPrefix
    return Invoke-WsProcess -FilePath (Get-TestPwsh) -ArgumentList ($pre + @('-File', $pane, '-SquadDir', $SquadDir, '-Task', $Task)) -Environment $envs
}

function Wait-TestCondition([scriptblock]$Condition, [int]$Seconds = 15) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        if (& $Condition) { return $true }
        Start-Sleep -Milliseconds 200
    }
    return $false
}

Describe 'git worktrees' {
    $repo = New-TestRepo
    $parent = Split-Path -Parent $repo
    $wtRoot = Join-Path $parent 'app.winsquad'
    $wtA = Join-Path $wtRoot 'a'

    It 'creates, reuses and refuses worktrees' {
        Assert-Equal 'created' (New-WsWorktree -Repo $repo -Path $wtA -Branch 'squad/a' -Base 'main')
        Assert-Equal 'reused' (New-WsWorktree -Repo $repo -Path $wtA -Branch 'squad/a' -Base 'main')
        Assert-Throws { New-WsWorktree -Repo $repo -Path $wtA -Branch 'squad/other' -Base 'main' } "is on branch 'squad/a'"
        Assert-Throws { New-WsWorktree -Repo $repo -Path (Join-Path $wtRoot 'b') -Branch 'squad/a' -Base 'main' } 'already checked out'
        $busy = Join-Path $wtRoot 'c'
        New-Item -ItemType Directory -Force -Path $busy | Out-Null
        [IO.File]::WriteAllText((Join-Path $busy 'x.txt'), 'x')
        Assert-Throws { New-WsWorktree -Repo $repo -Path $busy -Branch 'squad/c' -Base 'main' } 'not a worktree'
        Invoke-TestGit $repo @('branch', 'squad/d') | Out-Null
        Assert-Equal 'attached' (New-WsWorktree -Repo $repo -Path (Join-Path $wtRoot 'd') -Branch 'squad/d' -Base 'main')
    }
    It 'finds the main worktree from inside a task worktree' {
        $r = Get-WsRepo $wtA
        Assert-True (Test-WsSamePath $r.root $repo) "root $($r.root)"
        Assert-True (Test-WsSamePath $r.current $wtA) 'current'
        Assert-Equal 'main' $r.branch
    }
    It 'counts commits, changed files and new files' {
        [IO.File]::WriteAllText((Join-Path $wtA 'feature.txt'), "one`n")
        Invoke-TestGit $wtA @('add', 'feature.txt') | Out-Null
        Invoke-TestGit $wtA @('commit', '-q', '-m', 'feature') | Out-Null
        [IO.File]::WriteAllText((Join-Path $wtA 'README.md'), "# app`nchanged`n")
        [IO.File]::WriteAllText((Join-Path $wtA 'new.txt'), "new`n")
        $info = Get-WsTaskGitInfo -Worktree $wtA -Base 'main'
        Assert-Equal 1 $info.ahead 'ahead'
        Assert-Equal 1 $info.dirty 'dirty'
        Assert-Equal 1 $info.untracked 'untracked'
        Assert-Match '2 files changed' $info.shortstat
        Assert-True ($null -ne $info.lastChange) 'last change time'
        Assert-True ($null -ne $info.lastCommit) 'last commit time'
    }
    It 'keeps its exclude block apart from the user''s lines' {
        $common = (Get-WsRepo $repo).commonDir
        $ex = Join-Path (Join-Path $common 'info') 'exclude'
        $orig = if (Test-Path -LiteralPath $ex) { Read-WsTextFile $ex } else { '' }
        Add-WsExcludeBlock $common @('/.winsquad/', '/.claude/settings.local.json')
        Add-WsExcludeBlock $common @('/.winsquad/')
        $t = Read-WsTextFile $ex
        Assert-Equal 1 ([regex]::Matches($t, '>>> winsquad')).Count 'one block'
        Assert-False ($t -match 'settings\.local') 'block replaced, not appended'
        New-Item -ItemType Directory -Force -Path (Join-Path $wtA '.winsquad') | Out-Null
        [IO.File]::WriteAllText((Join-Path (Join-Path $wtA '.winsquad') 'prompt.md'), 'p')
        $st = Get-WsPorcelainStatus $wtA
        Assert-False (($st -join "`n") -match '\.winsquad') 'excluded in the task worktree'
        Remove-WsExcludeBlock $common
        Assert-Equal $orig (Read-WsTextFile $ex) 'restored'
    }
    Remove-TestDir $parent
}

Describe 'CLI end to end' {
    $repo = New-TestRepo 'shop app'
    $parent = Split-Path -Parent $repo
    $wtRoot = Join-Path $parent 'shop app.winsquad'
    $common = (Get-WsRepo $repo).commonDir
    $squadDir = Join-Path (Join-Path $common 'winsquad') 'shop'
    $prompt = 'Fix "the bug" in src\app.ts\' + "`n" + 'Then: run `npm test` & report 100%.' + "`n" + [string][char]0x043F + [char]0x0440 + [char]0x0438 + ' "all quoted"'

    It 'init writes a config and refuses to overwrite it' {
        $r = Invoke-TestCli -Cwd $repo -Arguments @('init')
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        Assert-True (Test-Path -LiteralPath (Join-Path $repo 'winsquad.json')) 'config written'
        $r2 = Invoke-TestCli -Cwd $repo -Arguments @('init')
        Assert-Equal 1 $r2.ExitCode
        Assert-Match 'already exists' $r2.Stdout
    }
    It 'doctor runs anywhere' {
        $d = Invoke-TestCli -Cwd $repo -Arguments @('doctor')
        Assert-Equal 0 $d.ExitCode ($d.Stdout + $d.Stderr)
        Assert-Match 'git \d+\.\d+' $d.Stdout
        Assert-Match 'config: ' $d.Stdout
    }

    $py = if ($script:Py) { $script:Py } else { 'python' }
    $cfg = [ordered]@{
        name  = 'shop'
        copy  = @('.env')
        tasks = @(
            [ordered]@{ name = 'api'; agent = 'claude'; command = @($py, (Join-Path $script:Fixtures 'record-args.py')); prompt = $prompt; env = [ordered]@{ WS_CUSTOM = 'hello' } },
            [ordered]@{ name = 'ui'; agent = 'codex'; command = @((Join-Path $script:Fixtures 'shim-agent.ps1')); prompt = $prompt },
            [ordered]@{ name = 'notes'; agent = 'shell' }
        )
    }
    Write-WsJsonFile (Join-Path $repo 'winsquad.json') $cfg
    [IO.File]::WriteAllText((Join-Path $repo '.env'), "SECRET=1`n")
    Invoke-TestGit $repo @('add', 'winsquad.json') | Out-Null
    Invoke-TestGit $repo @('commit', '-q', '-m', 'add squad') | Out-Null

    It 'up --dry-run prints the plan and changes nothing' {
        $r = Invoke-TestCli -Cwd $repo -Arguments @('up', '--dry-run')
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        Assert-Match 'dry run' $r.Stdout
        Assert-Match 'new branch \+ worktree' $r.Stdout
        Assert-False (Test-Path -LiteralPath $wtRoot) 'no worktrees yet'
    }
    It 'up creates worktrees, prompts, hooks and launch specs' {
        $r = Invoke-TestCli -Cwd $repo -Arguments @('up') -Environment @{ WINSQUAD_NO_LAUNCH = '1' }
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        $api = Join-Path $wtRoot 'api'
        Assert-True (Test-Path -LiteralPath (Join-Path $api 'README.md')) 'worktree checked out'
        Assert-Equal $prompt (Read-WsTextFile (Join-Path (Join-Path $api '.winsquad') 'prompt.md')) 'prompt file'
        Assert-Equal "SECRET=1`n" (Read-WsTextFile (Join-Path $api '.env')) 'copied .env'
        $settings = Read-WsJsonFile (Join-Path (Join-Path $api '.claude') 'settings.local.json')
        Assert-Match 'notify --agent claude --task api --event done' $settings.hooks.Stop[0].hooks[0].command
        $st = Get-WsPorcelainStatus $api
        Assert-Equal '' ($st -join ',') 'winsquad files and the copied .env are git-excluded'
        $state = Read-WsJsonFile (Join-Path $squadDir 'state.json')
        Assert-Equal 3 @($state.tasks).Count
        Assert-Equal 'main' $state.base
        $ui = Read-WsJsonFile (Join-Path (Join-Path (Join-Path $squadDir 'tasks') 'ui') 'launch.json')
        Assert-Equal '-c' $ui.args[0]
        Assert-Match '^notify=\[' $ui.args[1]
        $branches = Invoke-TestGit $repo @('branch', '--list', 'squad/*')
        Assert-Match 'squad/api' $branches
        Assert-Match 'squad/notes' $branches
    }
    It 'up again skips nothing it does not need to and keeps state' {
        $r = Invoke-TestCli -Cwd $repo -Arguments @('up', '--only', 'notes') -Environment @{ WINSQUAD_NO_LAUNCH = '1' }
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        Assert-Match 'existing worktree' $r.Stdout
        $state = Read-WsJsonFile (Join-Path $squadDir 'state.json')
        Assert-Equal 3 @($state.tasks).Count 'other tasks stay in state'
    }
    It 'pane passes the prompt to a native agent exactly' -Skip $script:NoPy {
        $out = Join-Path $parent 'api-out.json'
        $r = Invoke-TestPane -SquadDir $squadDir -Task 'api' -Environment @{ WS_FAKE_OUT = $out; WS_FAKE_EXIT = '3' }
        Assert-True (Test-Path -LiteralPath $out) ("agent did not run: " + $r.Stdout + $r.Stderr)
        $data = ConvertFrom-WsJson (Read-WsTextFile $out)
        Assert-Equal 1 @($data.args).Count ('args: ' + (ConvertTo-WsJson $data.args -Compress))
        Assert-Equal $prompt $data.args[0] 'prompt round trip'
        Assert-Equal 'api' $data.task
        Assert-Equal 'hello' $data.custom
        Assert-True (Test-WsSamePath $data.cwd (Join-Path $wtRoot 'api')) "cwd $($data.cwd)"
        $last = Read-WsJsonFile (Join-Path (Join-Path (Join-Path $squadDir 'tasks') 'api') 'last.json')
        Assert-Equal 'exit' $last.kind
        Assert-Match 'code 3' $last.title
    }
    It 'pane passes arguments through an npm-style .ps1 shim' -Skip $script:NoPy {
        $out = Join-Path $parent 'ui-out.json'
        $r = Invoke-TestPane -SquadDir $squadDir -Task 'ui' -Environment @{ WS_FAKE_OUT = $out; WS_TEST_PYTHON = $script:Py }
        Assert-True (Test-Path -LiteralPath $out) ("agent did not run: " + $r.Stdout + $r.Stderr)
        $data = ConvertFrom-WsJson (Read-WsTextFile $out)
        Assert-Equal 3 @($data.args).Count ('args: ' + (ConvertTo-WsJson $data.args -Compress))
        Assert-Equal '-c' $data.args[0]
        Assert-Match '^notify=\[.*--task.*ui' $data.args[1]
        Assert-Equal $prompt $data.args[2] 'prompt round trip through the shim'
    }
    It 'notify reads a Claude Code payload from stdin and prints nothing' {
        $payload = '{"hook_event_name":"Notification","notification_type":"permission_prompt","message":"Claude needs your permission to use Bash"}'
        $entry = Join-Path (Join-Path $script:TestRoot 'src') 'winsquad.ps1'
        $r = Invoke-WsProcess -FilePath (Get-TestPwsh) -ArgumentList ((Get-TestPwshPrefix) + @('-File', $entry, 'notify', '--agent', 'claude', '--task', 'api', '--event', 'waiting')) -WorkingDirectory (Join-Path $wtRoot 'api') -Environment @{ WINSQUAD_NO_TOAST = '1' } -InputText $payload
        Assert-Equal 0 $r.ExitCode $r.Stderr
        Assert-Equal '' $r.Stdout 'stdout must stay empty for hooks'
        $last = Read-WsJsonFile (Join-Path (Join-Path (Join-Path $squadDir 'tasks') 'api') 'last.json')
        Assert-Equal 'waiting' $last.kind
        Assert-Equal 'Claude needs your permission to use Bash' $last.message
        Assert-Equal 'api - claude is waiting for you' $last.title
    }
    It 'notify finds the task from the working directory (Codex style)' {
        $entry = Join-Path (Join-Path $script:TestRoot 'src') 'winsquad.ps1'
        $json = '{"type":"agent-turn-complete","last-assistant-message":"Done: \"ui\" is responsive now.","cwd":"x"}'
        $r = Invoke-WsProcess -FilePath (Get-TestPwsh) -ArgumentList ((Get-TestPwshPrefix) + @('-File', $entry, 'notify', $json)) -WorkingDirectory (Join-Path (Join-Path $wtRoot 'ui') '.winsquad') -Environment @{ WINSQUAD_NO_TOAST = '1' }
        Assert-Equal 0 $r.ExitCode $r.Stderr
        $last = Read-WsJsonFile (Join-Path (Join-Path (Join-Path $squadDir 'tasks') 'ui') 'last.json')
        Assert-Equal 'done' $last.kind
        Assert-Equal 'Done: "ui" is responsive now.' $last.message
    }
    It 'status reports state, changes and activity' {
        [IO.File]::WriteAllText((Join-Path (Join-Path $wtRoot 'api') 'todo.txt'), "todo`n")
        # Pretend the api pane is alive: record this test process as its pane.
        $me = Get-Process -Id $PID
        Write-WsJsonFile (Join-Path (Join-Path (Join-Path $squadDir 'tasks') 'api') 'pane.json') ([ordered]@{ pid = $PID; started = (ConvertTo-WsIsoTime $me.StartTime.ToUniversalTime()) })
        $r = Invoke-TestCli -Cwd $repo -Arguments @('status', '--json')
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        $s = ConvertFrom-WsJson $r.Stdout
        $byName = @{}
        foreach ($t in $s.tasks) { $byName[$t.task] = $t }
        # todo.txt was written after the "waiting" event, so api reads as working again
        Assert-True (@('needs you', 'working') -contains $byName['api'].state) "api state $($byName['api'].state)"
        Assert-Equal 'not started' $byName['notes'].state
        if ($script:Py) { Assert-Equal 'stopped' $byName['ui'].state }
        Assert-Match '1 new' $byName['api'].changes
        $text = Invoke-TestCli -Cwd $repo -Arguments @('status')
        Assert-Equal 0 $text.ExitCode
        Assert-Match 'TASK\s+AGENT\s+STATE' $text.Stdout
    }
    It 'down stops a running agent and the pane exits with 0' -Skip $script:NoPy {
        $out = Join-Path $parent 'api-long.json'
        $pane = Join-Path (Join-Path $script:TestRoot 'src') 'pane.ps1'
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = Get-TestPwsh
        $psi.Arguments = Join-WsCommandLine ((Get-TestPwshPrefix) + @('-File', $pane, '-SquadDir', $squadDir, '-Task', 'api'))
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.EnvironmentVariables['WS_FAKE_OUT'] = $out
        $psi.EnvironmentVariables['WS_FAKE_SLEEP'] = '120'
        $psi.EnvironmentVariables['WINSQUAD_NO_TOAST'] = '1'
        $p = [System.Diagnostics.Process]::Start($psi)
        try {
            Assert-True (Wait-TestCondition { Test-Path -LiteralPath $out } 30) 'agent started'
            $r = Invoke-TestCli -Cwd $repo -Arguments @('down', 'api')
            Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
            Assert-Match 'api: stopped' $r.Stdout
            Assert-True ($p.WaitForExit(15000)) 'pane exited'
            Assert-Equal 0 $p.ExitCode 'pane exit code'
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }
    It 'diff summarises every task' {
        $r = Invoke-TestCli -Cwd $repo -Arguments @('diff')
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        Assert-Match '== api \(squad/api\) vs main' $r.Stdout
        Assert-Match 'new files \(not in git yet\): todo\.txt' $r.Stdout
        Assert-False ($r.Stdout -match '\.env') 'the copied .env stays out of git'
    }
    It 'merge refuses uncommitted work, then merges it with --commit' {
        $api = Join-Path $wtRoot 'api'
        [IO.File]::WriteAllText((Join-Path $api 'feature.txt'), "feature`n")
        $r = Invoke-TestCli -Cwd $repo -Arguments @('merge', 'api')
        Assert-Equal 1 $r.ExitCode
        Assert-Match 'uncommitted change' $r.Stdout
        $r = Invoke-TestCli -Cwd $repo -Arguments @('merge', 'api', '--commit', '-m', 'api: add feature')
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        Assert-Match 'merged squad/api' $r.Stdout
        $tree = Invoke-TestGit $repo @('ls-tree', '--name-only', 'HEAD')
        Assert-Match 'feature.txt' $tree
        Assert-False ($tree -match '\.env') '.env was not committed'
        $r = Invoke-TestCli -Cwd $repo -Arguments @('merge', 'api')
        Assert-Match 'nothing to merge' $r.Stdout
    }
    It 'clean refuses running or dirty tasks, then removes everything with --force' {
        Remove-Item -LiteralPath (Join-Path (Join-Path (Join-Path $squadDir 'tasks') 'api') 'pane.json') -Force -ErrorAction SilentlyContinue
        [IO.File]::WriteAllText((Join-Path (Join-Path $wtRoot 'ui') 'wip.txt'), 'wip')
        $r = Invoke-TestCli -Cwd $repo -Arguments @('clean', '--branches')
        Assert-Equal 1 $r.ExitCode
        Assert-Match 'ui: 1 uncommitted change' $r.Stdout
        Assert-Match 'api: removed' $r.Stdout
        Assert-Match 'notes: removed' $r.Stdout
        Assert-False (Test-Path -LiteralPath (Join-Path $wtRoot 'api')) 'api worktree removed'
        Assert-False ((Invoke-TestGit $repo @('branch', '--list', 'squad/api')) -match 'squad/api') 'merged branch deleted'
        $r = Invoke-TestCli -Cwd $repo -Arguments @('clean', '--force', '--branches')
        Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
        Assert-False (Test-Path -LiteralPath $wtRoot) 'worktree folder removed'
        Assert-False (Test-Path -LiteralPath $squadDir) 'state removed'
        Assert-Equal '' ((Invoke-TestGit $repo @('branch', '--list', 'squad/*')).Trim()) 'branches removed'
        $ex = Join-Path (Join-Path $common 'info') 'exclude'
        Assert-False ((Read-WsTextFile $ex) -match 'winsquad') 'exclude block removed'
        $r = Invoke-TestCli -Cwd $repo -Arguments @('status')
        Assert-Equal 1 $r.ExitCode
        Assert-Match "run 'winsquad up' first" $r.Stdout
    }
    Remove-TestDir $parent
}

Describe 'Review regressions' {
    It 'notify returns even when stdin stays open and no squad env is set' {
        $repo = New-TestRepo 'hang'
        try {
            $entry = Join-Path (Join-Path $script:TestRoot 'src') 'winsquad.ps1'
            foreach ($agent in @('claude', 'codex')) {
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = Get-TestPwsh
                $psi.Arguments = Join-WsCommandLine ((Get-TestPwshPrefix) + @('-File', $entry, 'notify', '--agent', $agent, '--task', 'x', '--event', 'done'))
                $psi.UseShellExecute = $false
                $psi.RedirectStandardInput = $true
                $psi.RedirectStandardOutput = $true
                $psi.CreateNoWindow = $true
                $psi.WorkingDirectory = $repo
                $psi.EnvironmentVariables.Remove('WINSQUAD_HOME')
                $psi.EnvironmentVariables.Remove('WINSQUAD_TASK')
                $p = [System.Diagnostics.Process]::Start($psi)
                try {
                    Assert-True ($p.WaitForExit(20000)) "notify for $agent finished although stdin stayed open"
                    Assert-Equal 0 $p.ExitCode
                } finally { if (-not $p.HasExited) { $p.Kill() } }
            }
        } finally { Remove-TestDir (Split-Path -Parent $repo) }
    }
    It 'rejects reserved Windows names and the base branch, and keeps branches it did not create' {
        Assert-False (Test-WsTaskName 'con') 'con'
        Assert-False (Test-WsTaskName 'NUL.txt') 'nul.txt'
        Assert-True (Test-WsTaskName 'console') 'console is fine'
        $repo = New-TestRepo 'branches'
        $parent = Split-Path -Parent $repo
        try {
            Invoke-TestGit $repo @('branch', 'dev') | Out-Null
            Write-WsJsonFile (Join-Path $repo 'winsquad.json') ([ordered]@{ name = 'b'; tasks = @([ordered]@{ name = 'x'; agent = 'shell'; branch = 'main' }) })
            $r = Invoke-TestCli -Cwd $repo -Arguments @('up') -Environment @{ WINSQUAD_NO_LAUNCH = '1' }
            Assert-Equal 1 $r.ExitCode
            Write-WsJsonFile (Join-Path $repo 'winsquad.json') ([ordered]@{ name = 'b'; tasks = @([ordered]@{ name = 'x'; agent = 'shell'; branch = 'dev' }, [ordered]@{ name = 'y'; agent = 'shell' }) })
            $r = Invoke-TestCli -Cwd $repo -Arguments @('up') -Environment @{ WINSQUAD_NO_LAUNCH = '1' }
            Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
            $r = Invoke-TestCli -Cwd $repo -Arguments @('clean', '--branches', '--force')
            Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
            Assert-Match 'kept branch dev' $r.Stdout
            $b = Invoke-TestGit $repo @('branch', '--list')
            Assert-Match 'dev' $b
            Assert-False ($b -match 'squad/y') 'created branch deleted'
        } finally { Remove-TestDir $parent }
    }
    It 'does not git-exclude copy entries that contain tracked files' {
        $repo = New-TestRepo 'copytracked'
        $parent = Split-Path -Parent $repo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo 'data') | Out-Null
            [IO.File]::WriteAllText((Join-Path (Join-Path $repo 'data') 'a.txt'), 'a')
            Invoke-TestGit $repo @('add', '-A') | Out-Null
            Invoke-TestGit $repo @('commit', '-q', '-m', 'data') | Out-Null
            Write-WsJsonFile (Join-Path $repo 'winsquad.json') ([ordered]@{ name = 'c'; copy = @('data'); tasks = @([ordered]@{ name = 'x'; agent = 'shell' }) })
            $r = Invoke-TestCli -Cwd $repo -Arguments @('up') -Environment @{ WINSQUAD_NO_LAUNCH = '1' }
            Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
            Assert-Match 'contains files tracked by git' $r.Stdout
            $ex = Read-WsTextFile (Join-Path (Join-Path (Join-Path $repo '.git') 'info') 'exclude')
            Assert-False ($ex -match '(?m)^/data$') 'data not excluded'
            Invoke-TestCli -Cwd $repo -Arguments @('clean', '--force', '--branches') | Out-Null
        } finally { Remove-TestDir $parent }
    }
    It 'keeps tmux names free of dots and colons' {
        $p = [ordered]@{ task = 'v1.2'; title = 't'; dir = '/w'; color = ''; profile = ''; command = @('pwsh') }
        $cmds = New-WsTmuxCommands -Panes @($p) -Session 'winsquad-my.app'
        Assert-Equal 'winsquad-my-app' $cmds[0][4]
        Assert-Equal 'v1-2' $cmds[0][6]
    }
}
