# git plumbing: every call goes through Invoke-WsProcess so arguments are
# quoted correctly and stderr never turns into a PowerShell error record.

function Invoke-WsProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [string]$WorkingDirectory,
        [hashtable]$Environment,
        [string]$InputText
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = Join-WsCommandLine $ArgumentList
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    # Always give the child its own stdin: an inherited, never-closed pipe
    # (as hook runners can leave) would block git forever.
    $psi.RedirectStandardInput = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = $script:WsUtf8
    $psi.StandardErrorEncoding = $script:WsUtf8
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    if ($Environment) {
        foreach ($k in $Environment.Keys) { $psi.EnvironmentVariables[[string]$k] = [string]$Environment[$k] }
    }
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
    } catch {
        throw ("cannot start '{0}': {1}" -f $FilePath, $_.Exception.Message)
    }
    if ($PSBoundParameters.ContainsKey('InputText')) {
        $bytes = $script:WsUtf8.GetBytes($InputText)
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    }
    $p.StandardInput.Close()
    $errTask = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    $err = $errTask.Result
    return [pscustomobject]@{ ExitCode = $p.ExitCode; Stdout = $out; Stderr = $err }
}

function Invoke-WsGit {
    param(
        [Parameter(Mandatory = $true)][string]$Repo,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [switch]$AllowFail
    )
    $envs = @{ GIT_TERMINAL_PROMPT = '0'; GIT_OPTIONAL_LOCKS = '0' }
    $r = Invoke-WsProcess -FilePath 'git' -ArgumentList (@('-C', $Repo) + $Arguments) -Environment $envs
    if ($r.ExitCode -ne 0 -and -not $AllowFail) {
        $msg = ($r.Stderr + $r.Stdout).Trim()
        throw ("git {0} failed: {1}" -f ($Arguments -join ' '), $msg)
    }
    return $r
}

function Get-WsGitLines([string]$Text) {
    if ([string]::IsNullOrEmpty($Text)) { return , @() }
    return , @($Text -split "`r?`n" | Where-Object { $_ -ne '' })
}

function Get-WsGitVersion {
    try {
        $r = Invoke-WsProcess -FilePath 'git' -ArgumentList @('--version')
    } catch { return $null }
    if ($r.Stdout -match '(\d+)\.(\d+)(\.(\d+))?') {
        $patch = 0
        if ($Matches[4]) { $patch = [int]$Matches[4] }
        return New-Object Version ([int]$Matches[1]), ([int]$Matches[2]), $patch
    }
    return $null
}

function Get-WsWorktreeList([string]$Repo) {
    $r = Invoke-WsGit -Repo $Repo -Arguments @('worktree', 'list', '--porcelain')
    $items = New-Object System.Collections.Generic.List[object]
    $cur = $null
    foreach ($line in ($r.Stdout -split "`r?`n")) {
        if ($line -eq '') {
            if ($cur) { $items.Add($cur); $cur = $null }
            continue
        }
        if ($line.StartsWith('worktree ')) {
            if ($cur) { $items.Add($cur) }
            $cur = [ordered]@{ path = (Get-WsFullPath $line.Substring(9)); head = $null; branch = $null; bare = $false; detached = $false; locked = $false; prunable = $false }
            continue
        }
        if (-not $cur) { continue }
        if ($line.StartsWith('HEAD ')) { $cur.head = $line.Substring(5) }
        elseif ($line.StartsWith('branch ')) { $cur.branch = $line.Substring(7) -replace '^refs/heads/', '' }
        elseif ($line -eq 'bare') { $cur.bare = $true }
        elseif ($line -eq 'detached') { $cur.detached = $true }
        elseif ($line.StartsWith('locked')) { $cur.locked = $true }
        elseif ($line.StartsWith('prunable')) { $cur.prunable = $true }
    }
    if ($cur) { $items.Add($cur) }
    return , $items.ToArray()
}

function Get-WsRepo([string]$Path) {
    # Finds the main worktree even when called from inside a task worktree.
    if (-not $Path) { $Path = (Get-Location).ProviderPath }
    $r = Invoke-WsGit -Repo $Path -Arguments @('rev-parse', '--show-toplevel') -AllowFail
    if ($r.ExitCode -ne 0) { throw "not inside a git repository: $Path" }
    $top = Get-WsFullPath ($r.Stdout.Trim())
    $c = Invoke-WsGit -Repo $top -Arguments @('rev-parse', '--git-common-dir')
    $common = $c.Stdout.Trim()
    $common = Get-WsFullPath $common $top
    $list = Get-WsWorktreeList $top
    $main = $top
    if ($list.Count -gt 0 -and -not $list[0].bare) { $main = $list[0].path }
    $b = Invoke-WsGit -Repo $main -Arguments @('symbolic-ref', '--short', '-q', 'HEAD') -AllowFail
    $branch = $null
    if ($b.ExitCode -eq 0) { $branch = $b.Stdout.Trim() }
    return [ordered]@{ root = $main; current = $top; commonDir = $common; branch = $branch; worktrees = $list }
}

function Test-WsBranchExists([string]$Repo, [string]$Branch) {
    $r = Invoke-WsGit -Repo $Repo -Arguments @('show-ref', '--verify', '--quiet', ('refs/heads/' + $Branch)) -AllowFail
    return ($r.ExitCode -eq 0)
}

function Test-WsBranchName([string]$Repo, [string]$Branch) {
    $r = Invoke-WsGit -Repo $Repo -Arguments @('check-ref-format', '--branch', $Branch) -AllowFail
    return ($r.ExitCode -eq 0)
}

function Resolve-WsCommit([string]$Repo, [string]$Ref) {
    $r = Invoke-WsGit -Repo $Repo -Arguments @('rev-parse', '--verify', '--quiet', ($Ref + '^{commit}')) -AllowFail
    if ($r.ExitCode -ne 0) { return $null }
    return $r.Stdout.Trim()
}

function Find-WsWorktree($Worktrees, [string]$Path) {
    foreach ($w in $Worktrees) { if (Test-WsSamePath $w.path $Path) { return $w } }
    return $null
}

function New-WsWorktree {
    # Creates (or reuses) the worktree for one task. Returns 'created',
    # 'attached' (existing branch) or 'reused' (worktree already there).
    param(
        [Parameter(Mandatory = $true)][string]$Repo,
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Branch,
        [Parameter(Mandatory = $true)][string]$Base
    )
    $list = Get-WsWorktreeList $Repo
    $existing = Find-WsWorktree $list $Path
    if ($existing) {
        if ($existing.branch -ne $Branch) {
            $on = if ($existing.branch) { "branch '$($existing.branch)'" } else { 'a detached HEAD' }
            throw "worktree $Path is on $on, but the task wants '$Branch'"
        }
        return 'reused'
    }
    if (Test-Path -LiteralPath $Path) {
        $any = Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($any) { throw "$Path already exists and is not a worktree of this repository; move it away or set worktreeRoot" }
    }
    if (Test-WsBranchExists $Repo $Branch) {
        foreach ($w in $list) {
            if ($w.branch -eq $Branch) { throw "branch '$Branch' is already checked out at $($w.path)" }
        }
        Invoke-WsGit -Repo $Repo -Arguments @('worktree', 'add', $Path, $Branch) | Out-Null
        return 'attached'
    }
    Invoke-WsGit -Repo $Repo -Arguments @('worktree', 'add', '-b', $Branch, $Path, $Base) | Out-Null
    return 'created'
}

function Get-WsPorcelainStatus([string]$Worktree) {
    # Lines of `git status --porcelain` (tracked changes and untracked files).
    $r = Invoke-WsGit -Repo $Worktree -Arguments @('-c', 'core.quotepath=false', 'status', '--porcelain', '--untracked-files=all') -AllowFail
    if ($r.ExitCode -ne 0) { return $null }
    return Get-WsGitLines $r.Stdout
}

function Get-WsTaskGitInfo {
    param([string]$Worktree, [string]$Base)
    $info = [ordered]@{ exists = $false; branch = $null; ahead = 0; behind = 0; dirty = 0; untracked = 0; mergeBase = $null; lastCommit = $null; lastChange = $null; shortstat = '' }
    if (-not (Test-Path -LiteralPath $Worktree)) { return $info }
    $info.exists = $true
    $b = Invoke-WsGit -Repo $Worktree -Arguments @('symbolic-ref', '--short', '-q', 'HEAD') -AllowFail
    if ($b.ExitCode -eq 0) { $info.branch = $b.Stdout.Trim() }
    $status = Get-WsPorcelainStatus $Worktree
    $newest = $null
    if ($status) {
        foreach ($line in $status) {
            if ($line.StartsWith('??')) { $info.untracked++ } else { $info.dirty++ }
            $rel = $line.Substring(3)
            if ($rel -match ' -> ') { $rel = ($rel -split ' -> ')[-1] }
            $rel = $rel.Trim('"')
            $full = Join-Path $Worktree $rel
            if (Test-Path -LiteralPath $full -PathType Leaf) {
                $t = (Get-Item -LiteralPath $full -Force).LastWriteTimeUtc
                if (-not $newest -or $t -gt $newest) { $newest = $t }
            }
        }
    }
    $info.lastChange = $newest
    if ($Base) {
        $mb = Invoke-WsGit -Repo $Worktree -Arguments @('merge-base', $Base, 'HEAD') -AllowFail
        if ($mb.ExitCode -eq 0) {
            $info.mergeBase = $mb.Stdout.Trim()
            $c = Invoke-WsGit -Repo $Worktree -Arguments @('rev-list', '--left-right', '--count', ($Base + '...HEAD')) -AllowFail
            if ($c.ExitCode -eq 0 -and $c.Stdout -match '(\d+)\s+(\d+)') { $info.behind = [int]$Matches[1]; $info.ahead = [int]$Matches[2] }
            $s = Invoke-WsGit -Repo $Worktree -Arguments @('diff', '--shortstat', $info.mergeBase) -AllowFail
            if ($s.ExitCode -eq 0) { $info.shortstat = $s.Stdout.Trim() }
        }
    }
    if ($info.ahead -gt 0) {
        $l = Invoke-WsGit -Repo $Worktree -Arguments @('log', '-1', '--format=%ct', 'HEAD') -AllowFail
        if ($l.ExitCode -eq 0 -and $l.Stdout.Trim() -match '^\d+$') {
            $info.lastCommit = [DateTimeOffset]::FromUnixTimeSeconds([long]$l.Stdout.Trim()).UtcDateTime
        }
    }
    return $info
}

function Add-WsExcludeBlock {
    # Adds winsquad's lines to <git-common-dir>/info/exclude (shared by all
    # worktrees) inside a marked block, so `clean` can take them out again.
    param([string]$CommonDir, [string[]]$Patterns)
    $path = Join-Path (Join-Path $CommonDir 'info') 'exclude'
    $text = ''
    if (Test-Path -LiteralPath $path) { $text = Read-WsTextFile $path }
    $text = Remove-WsExcludeBlockText $text
    $block = @('# >>> winsquad (managed; removed by "winsquad clean")') + $Patterns + @('# <<< winsquad')
    if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { $text += "`n" }
    $text += ($block -join "`n") + "`n"
    Write-WsTextFile $path $text
}

function Remove-WsExcludeBlockText([string]$Text) {
    $pattern = '(?ms)^# >>> winsquad[^\n]*\n.*?^# <<< winsquad[^\n]*(\n|$)'
    return [regex]::Replace($Text, $pattern, '')
}

function Remove-WsExcludeBlock([string]$CommonDir) {
    $path = Join-Path (Join-Path $CommonDir 'info') 'exclude'
    if (-not (Test-Path -LiteralPath $path)) { return }
    $text = Read-WsTextFile $path
    $new = Remove-WsExcludeBlockText $text
    if ($new -ne $text) { Write-WsTextFile $path $new }
}

function Test-WsTracked([string]$Worktree, [string]$RelativePath) {
    $r = Invoke-WsGit -Repo $Worktree -Arguments @('ls-files', '--error-unmatch', '--', $RelativePath) -AllowFail
    return ($r.ExitCode -eq 0)
}
