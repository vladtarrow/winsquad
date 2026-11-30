# Launch plans: pure functions that turn panes into wt.exe / tmux /
# Start-Process calls. No side effects here, so they are easy to test.
#
# A pane is @{ task; title; dir; color; profile; command = [string[]] }.

function Get-WsGridShape([int]$Count) {
    # Rows per column for $Count panes. Columns = ceil(sqrt(n)); the extra
    # panes go to the right-hand columns. 3 -> 1,2   4 -> 2,2   5 -> 1,2,2
    if ($Count -le 1) { return , @(1) }
    $cols = [int][Math]::Ceiling([Math]::Sqrt($Count))
    $base = [int][Math]::Floor($Count / $cols)
    $extra = $Count % $cols
    $rows = New-Object System.Collections.Generic.List[int]
    for ($c = 0; $c -lt $cols; $c++) {
        $r = $base
        if ($c -ge ($cols - $extra)) { $r++ }
        $rows.Add($r)
    }
    return , $rows.ToArray()
}

function Split-WsChunks($Items, [int]$Size) {
    $chunks = New-Object System.Collections.Generic.List[object]
    $all = @($Items)
    for ($i = 0; $i -lt $all.Count; $i += $Size) {
        $end = [Math]::Min($i + $Size, $all.Count) - 1
        $chunks.Add(@($all[$i..$end]))
    }
    return , $chunks.ToArray()
}

function Assert-WsWtSafe([string]$Value, [string]$What) {
    # wt.exe splits its command line on ';' and drops embedded quotes.
    if ($Value.IndexOf(';') -ge 0) { throw "$What contains ';', which Windows Terminal treats as a command separator: $Value" }
    if ($Value.IndexOf([char]34) -ge 0) { throw "$What contains a double quote, which Windows Terminal cannot pass through: $Value" }
}

function ConvertTo-WsWtTitle([string]$Title) {
    $t = $Title -replace '[;"\r\n\t]', ' '
    return $t.Trim()
}

function Get-WsWtPaneArguments($Pane) {
    $a = New-Object System.Collections.Generic.List[string]
    $a.Add('--title'); $a.Add((ConvertTo-WsWtTitle $Pane.title))
    $a.Add('--suppressApplicationTitle')
    if ($Pane.color) { $a.Add('--tabColor'); $a.Add($Pane.color) }
    if ($Pane.profile) { Assert-WsWtSafe $Pane.profile 'profile name'; $a.Add('-p'); $a.Add($Pane.profile) }
    Assert-WsWtSafe $Pane.dir 'worktree path'
    $a.Add('-d'); $a.Add($Pane.dir)
    foreach ($c in $Pane.command) { Assert-WsWtSafe $c 'pane command'; $a.Add($c) }
    return , $a.ToArray()
}

function New-WsWtArguments {
    # argv for wt.exe that opens every pane. Grid layout: panes fill
    # columns left to right, top to bottom; up to $PanesPerTab per tab.
    param(
        [Parameter(Mandatory = $true)]$Panes,
        [string]$Window,
        [string]$Layout = 'grid',
        [int]$PanesPerTab = 4
    )
    $argv = New-Object System.Collections.Generic.List[string]
    if ($Window) { Assert-WsWtSafe $Window 'window name'; $argv.Add('-w'); $argv.Add($Window) }
    $size = if ($Layout -eq 'tabs') { 1 } else { [Math]::Max(1, $PanesPerTab) }
    $chunks = Split-WsChunks $Panes $size
    $firstTab = $true
    foreach ($chunk in $chunks) {
        if (-not $firstTab) { $argv.Add(';') }
        $firstTab = $false
        $shape = Get-WsGridShape $chunk.Count
        $cols = $shape.Count
        $grid = @()
        $k = 0
        for ($c = 0; $c -lt $cols; $c++) {
            $grid += , @($chunk[$k..($k + $shape[$c] - 1)])
            $k += $shape[$c]
        }
        $argv.Add('new-tab')
        $argv.AddRange([string[]](Get-WsWtPaneArguments $grid[0][0]))
        # Columns: each split gives the new (right) pane its share of the
        # remaining width, so all columns end up equal.
        for ($c = 1; $c -lt $cols; $c++) {
            $argv.Add(';'); $argv.Add('split-pane'); $argv.Add('-V')
            $argv.Add('-s'); $argv.Add((Format-WsNumber (($cols - $c) / ($cols - $c + 1))))
            $argv.AddRange([string[]](Get-WsWtPaneArguments $grid[$c][0]))
        }
        # Rows: walk the columns right to left. After a column is split, the
        # pane on its left is still whole, so "move-focus left" lands on it.
        for ($c = $cols - 1; $c -ge 0; $c--) {
            $rows = $shape[$c]
            for ($r = 1; $r -lt $rows; $r++) {
                $argv.Add(';'); $argv.Add('split-pane'); $argv.Add('-H')
                $argv.Add('-s'); $argv.Add((Format-WsNumber (($rows - $r) / ($rows - $r + 1))))
                $argv.AddRange([string[]](Get-WsWtPaneArguments $grid[$c][$r]))
            }
            if ($c -gt 0) { $argv.Add(';'); $argv.Add('move-focus'); $argv.Add('left') }
        }
        if ($chunk.Count -gt 1) { $argv.Add(';'); $argv.Add('move-focus'); $argv.Add('first') }
    }
    if ($chunks.Count -gt 1) { $argv.Add(';'); $argv.Add('focus-tab'); $argv.Add('-t'); $argv.Add('0') }
    return , $argv.ToArray()
}

function New-WsTmuxCommands {
    # tmux commands (argv arrays) for the Linux/macOS fallback.
    param(
        [Parameter(Mandatory = $true)]$Panes,
        [Parameter(Mandatory = $true)][string]$Session,
        [string]$Layout = 'grid',
        [int]$PanesPerTab = 4
    )
    $cmds = New-Object System.Collections.Generic.List[object]
    # tmux turns '.' and ':' in names into target syntax; keep names plain.
    $Session = $Session -replace '[.:]', '-'
    $size = if ($Layout -eq 'tabs') { 1 } else { [Math]::Max(1, $PanesPerTab) }
    $chunks = Split-WsChunks $Panes $size
    $w = 0
    foreach ($chunk in $chunks) {
        $first = $chunk[0]
        $shell = (@($first.command) | ForEach-Object { ConvertTo-WsShellQuoted $_ }) -join ' '
        $winName = $first.task -replace '[.:]', '-'
        if ($chunk.Count -gt 1) { $winName = 'squad-' + ($w + 1) }
        if ($w -eq 0) {
            $cmds.Add(@('tmux', 'new-session', '-d', '-s', $Session, '-n', $winName, '-c', $first.dir, $shell))
        } else {
            $cmds.Add(@('tmux', 'new-window', '-t', $Session, '-n', $winName, '-c', $first.dir, $shell))
        }
        $target = '{0}:{1}' -f $Session, $winName
        for ($i = 1; $i -lt $chunk.Count; $i++) {
            $p = $chunk[$i]
            $sh = (@($p.command) | ForEach-Object { ConvertTo-WsShellQuoted $_ }) -join ' '
            $cmds.Add(@('tmux', 'split-window', '-t', $target, '-c', $p.dir, $sh))
            $cmds.Add(@('tmux', 'select-layout', '-t', $target, 'tiled'))
        }
        $w++
    }
    $cmds.Add(@('tmux', 'select-window', '-t', ('{0}:{1}' -f $Session, $(if ($chunks[0].Count -gt 1) { 'squad-1' } else { $chunks[0][0].task -replace '[.:]', '-' }))))
    return , $cmds.ToArray()
}

function New-WsWindowsLaunches {
    # Fallback without Windows Terminal: one PowerShell console per pane.
    param([Parameter(Mandatory = $true)]$Panes)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($p in @($Panes)) {
        $cmd = @($p.command)
        $list.Add([ordered]@{
            filePath         = $cmd[0]
            arguments        = Join-WsCommandLine @($cmd | Select-Object -Skip 1)
            workingDirectory = $p.dir
            task             = $p.task
        })
    }
    return , $list.ToArray()
}

function Get-WsPaneCommand {
    # The command each pane runs: PowerShell with pane.ps1, which sets up
    # the environment and starts the agent.
    param(
        [Parameter(Mandatory = $true)][string]$PaneScript,
        [Parameter(Mandatory = $true)][string]$SquadDir,
        [Parameter(Mandatory = $true)][string]$Task,
        [string]$Shell = 'powershell',
        [switch]$NoProfile
    )
    $exe = if ($Shell -eq 'pwsh') { 'pwsh' } elseif ($script:WsIsWindows) { 'powershell.exe' } else { 'pwsh' }
    if ($exe -eq 'pwsh' -and $script:WsIsWindows) { $exe = 'pwsh.exe' }
    $cmd = New-Object System.Collections.Generic.List[string]
    $cmd.Add($exe); $cmd.Add('-NoLogo'); $cmd.Add('-NoExit')
    if ($NoProfile) { $cmd.Add('-NoProfile') }
    if ($script:WsIsWindows) { $cmd.Add('-ExecutionPolicy'); $cmd.Add('Bypass') }
    $cmd.Add('-File'); $cmd.Add($PaneScript)
    $cmd.Add('-SquadDir'); $cmd.Add($SquadDir)
    $cmd.Add('-Task'); $cmd.Add($Task)
    return , $cmd.ToArray()
}
