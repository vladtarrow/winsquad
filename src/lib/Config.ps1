# Squad config: winsquad.json (JSON with // comments and trailing commas).

$script:WsConfigFileName = 'winsquad.json'

# Built-in agent presets. Every flag here was checked against the agent's
# own docs (2026-11). "hooks" says how winsquad wires notifications.
#   prompt: arguments that pass the starting prompt; {prompt} is the text,
#           {promptFile} the path of .winsquad\prompt.md in the worktree.
$script:WsAgentPresets = [ordered]@{
    claude   = [ordered]@{ command = @('claude');   prompt = @('{prompt}');                       hooks = 'claude' }
    codex    = [ordered]@{ command = @('codex');    prompt = @('{prompt}');                       hooks = 'codex' }
    gemini   = [ordered]@{ command = @('gemini');   prompt = @('-i', '{prompt}');                 hooks = 'gemini' }
    copilot  = [ordered]@{ command = @('copilot');  prompt = @('-i', '{prompt}');                 hooks = 'copilot' }
    cursor   = [ordered]@{ command = @('agent');    prompt = @('{prompt}');                       hooks = 'none' }
    aider    = [ordered]@{ command = @('aider');    prompt = @('--message-file', '{promptFile}'); hooks = 'aider' }
    opencode = [ordered]@{ command = @('opencode'); prompt = @();                                  hooks = 'none' }
    shell    = [ordered]@{ command = @();           prompt = @();                                 hooks = 'none' }
    demo     = [ordered]@{ command = @('{winsquad}/examples/demo-agent.ps1'); prompt = @('{promptFile}'); hooks = 'none' }
}

$script:WsHookKinds = @('claude', 'codex', 'gemini', 'copilot', 'aider', 'none')
$script:WsConfigKeys = @('$schema', 'name', 'base', 'branchPrefix', 'worktreeRoot', 'layout', 'panesPerTab', 'terminal', 'window', 'profile', 'shell', 'noProfile', 'copy', 'agent', 'agents', 'notify', 'tasks', 'env')
$script:WsTaskKeys = @('name', 'agent', 'command', 'args', 'prompt', 'promptFile', 'branch', 'env', 'color', 'copy', 'profile', 'hooks')
$script:WsAgentKeys = @('extends', 'command', 'args', 'promptArgs', 'hooks')
$script:WsLayouts = @('grid', 'tabs')
$script:WsTerminals = @('auto', 'wt', 'windows', 'tmux')
$script:WsNotifyEvents = @('waiting', 'done', 'exit')
$script:WsTabColors = @('#0078D4', '#E3008C', '#107C10', '#FFB900', '#8764B8', '#00B7C3', '#D83B01', '#B4009E', '#498205', '#767676')

function Test-WsTaskName([string]$Name) {
    # CON, NUL, COM1... cannot be folder names on Windows.
    if (($Name -split '\.')[0] -match '^(con|prn|aux|nul|com[0-9]|lpt[0-9])$') { return $false }
    return ($Name -cmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$') -and -not $Name.EndsWith('.') -and -not $Name.EndsWith('.lock')
}

function ConvertTo-WsStringArray($Value, [string]$Field, [System.Collections.Generic.List[string]]$Errors) {
    if ($null -eq $Value) { return , @() }
    if ($Value -is [string]) { return , (Split-WsCommandString $Value) }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($v in @($Value)) {
        if ($v -is [string] -or $v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [bool]) { $out.Add([string]$v) }
        else { $Errors.Add("$Field must be a string or a list of strings") ; break }
    }
    return , $out.ToArray()
}

function Get-WsOption($Table, [string]$Key, $Default) {
    # The leading comma keeps one-element lists as lists.
    if ($null -ne $Table -and $Table.Contains($Key) -and $null -ne $Table[$Key]) { return , $Table[$Key] }
    return , $Default
}

function Read-WsConfigText([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "config not found: $Path (run 'winsquad init' to create one)" }
    $text = Read-WsTextFile $Path
    try {
        $json = Remove-WsJsonComments $text
        $data = ConvertFrom-WsJson $json
    } catch {
        throw ("{0}: invalid JSON: {1}" -f $Path, $_.Exception.Message)
    }
    if (-not ($data -is [System.Collections.IDictionary])) { throw "${Path}: the top level must be an object" }
    return $data
}

function Resolve-WsAgentSpec([string]$AgentName, $UserAgents, [System.Collections.Generic.List[string]]$Errors, [string]$Where) {
    # Returns @{ name; command[]; prompt[]; hooks; args[] } for a preset, a
    # user-defined agent, or a raw command line.
    $spec = [ordered]@{ name = $AgentName; command = @(); prompt = @(); hooks = 'none'; args = @(); known = $false }
    $user = $null
    if ($UserAgents -and $UserAgents.Contains($AgentName)) { $user = $UserAgents[$AgentName] }
    $baseName = $AgentName
    if ($user -and $user.Contains('extends')) { $baseName = [string]$user['extends'] }
    if ($script:WsAgentPresets.Contains($baseName)) {
        $p = $script:WsAgentPresets[$baseName]
        $spec.command = @($p.command)
        $spec.prompt = @($p.prompt)
        $spec.hooks = $p.hooks
        $spec.known = $true
    } elseif ($user -and $user.Contains('extends')) {
        $Errors.Add("${Where}: agent '$AgentName' extends unknown preset '$baseName'")
    }
    if ($user) {
        if (-not ($user -is [System.Collections.IDictionary])) {
            $Errors.Add("agents.${AgentName} must be an object")
            return $spec
        }
        foreach ($k in @($user.Keys)) { if ($script:WsAgentKeys -notcontains $k) { $Errors.Add("agents.${AgentName}: unknown setting '$k'") } }
        if ($user.Contains('command')) { $spec.command = ConvertTo-WsStringArray $user['command'] "agents.$AgentName.command" $Errors }
        if ($user.Contains('promptArgs')) { $spec.prompt = ConvertTo-WsStringArray $user['promptArgs'] "agents.$AgentName.promptArgs" $Errors }
        if ($user.Contains('args')) { $spec.args = ConvertTo-WsStringArray $user['args'] "agents.$AgentName.args" $Errors }
        if ($user.Contains('hooks')) { $spec.hooks = [string]$user['hooks'] }
        $spec.known = $true
    }
    if (-not $spec.known) {
        # Not a preset: treat the value as a command line, e.g. "my-agent --fast".
        $spec.command = Split-WsCommandString $AgentName
        $spec.name = if ($spec.command.Count -gt 0) { [IO.Path]::GetFileNameWithoutExtension($spec.command[0]) } else { 'shell' }
    }
    return $spec
}

function Get-WsSquadConfig {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$RepoRoot
    )
    $data = Read-WsConfigText $Path
    $configDir = Split-Path -Parent (Get-WsFullPath $Path)
    if (-not $RepoRoot) { $RepoRoot = $configDir }
    $errors = New-Object System.Collections.Generic.List[string]

    foreach ($k in @($data.Keys)) { if ($script:WsConfigKeys -notcontains $k) { $errors.Add("unknown setting '$k'") } }

    $repoName = Split-Path -Leaf $RepoRoot
    $name = [string](Get-WsOption $data 'name' $repoName)
    $name = ($name -replace '[^A-Za-z0-9._-]', '-').Trim('-')
    if (-not $name) { $name = 'squad' }

    $layout = [string](Get-WsOption $data 'layout' 'grid')
    if ($script:WsLayouts -notcontains $layout) { $errors.Add("layout must be one of: $($script:WsLayouts -join ', ')") }
    $terminal = [string](Get-WsOption $data 'terminal' 'auto')
    if ($script:WsTerminals -notcontains $terminal) { $errors.Add("terminal must be one of: $($script:WsTerminals -join ', ')") }
    $panes = Get-WsOption $data 'panesPerTab' 4
    if (-not ($panes -is [int] -or $panes -is [long]) -or $panes -lt 1 -or $panes -gt 9) { $errors.Add('panesPerTab must be a whole number from 1 to 9'); $panes = 4 }

    $shellDefault = if ($script:WsIsWindows) { 'powershell' } else { 'pwsh' }
    $shell = [string](Get-WsOption $data 'shell' $shellDefault)
    if (@('powershell', 'pwsh') -notcontains $shell) { $errors.Add("shell must be 'powershell' or 'pwsh'") }

    $worktreeRoot = Get-WsOption $data 'worktreeRoot' $null
    if ($worktreeRoot) { $worktreeRoot = Get-WsFullPath ([string]$worktreeRoot) $RepoRoot }
    else {
        # Default: a sibling folder, C:\code\app -> C:\code\app.winsquad\<task>
        $parent = Split-Path -Parent $RepoRoot
        if (-not $parent) { $parent = $RepoRoot }
        $worktreeRoot = Get-WsFullPath (Join-Path $parent ($repoName + '.winsquad'))
    }

    $notify = Get-WsOption $data 'notify' ([ordered]@{})
    $toast = $true
    $events = @($script:WsNotifyEvents)
    if ($notify -is [bool]) { $toast = $notify; $notify = [ordered]@{} }
    elseif ($notify -is [System.Collections.IDictionary]) {
        if ($notify.Contains('toast')) { $toast = [bool]$notify['toast'] }
        if ($notify.Contains('events')) {
            $events = ConvertTo-WsStringArray $notify['events'] 'notify.events' $errors
            foreach ($e in $events) { if ($script:WsNotifyEvents -notcontains $e) { $errors.Add("notify.events: unknown event '$e' (use waiting, done, exit)") } }
        }
    } else { $errors.Add('notify must be true, false or an object') }

    $userAgents = Get-WsOption $data 'agents' ([ordered]@{})
    if (-not ($userAgents -is [System.Collections.IDictionary])) { $errors.Add('agents must be an object'); $userAgents = [ordered]@{} }

    $copyAll = ConvertTo-WsStringArray (Get-WsOption $data 'copy' @()) 'copy' $errors
    $envAll = Get-WsOption $data 'env' ([ordered]@{})
    if (-not ($envAll -is [System.Collections.IDictionary])) { $errors.Add('env must be an object of strings'); $envAll = [ordered]@{} }

    $defaultAgent = Get-WsOption $data 'agent' $null
    $branchPrefix = [string](Get-WsOption $data 'branchPrefix' 'squad/')

    $tasksIn = Get-WsOption $data 'tasks' $null
    $tasks = New-Object System.Collections.Generic.List[object]
    if ($null -eq $tasksIn -or -not ($tasksIn -is [array]) -or @($tasksIn).Count -eq 0) {
        $errors.Add('tasks must be a non-empty list')
        $tasksIn = @()
    }
    $seen = @{}
    $i = 0
    foreach ($t in @($tasksIn)) {
        $where = "tasks[$i]"
        if (-not ($t -is [System.Collections.IDictionary])) { $errors.Add("$where must be an object"); $i++; continue }
        foreach ($k in @($t.Keys)) { if ($script:WsTaskKeys -notcontains $k) { $errors.Add("${where}: unknown setting '$k'") } }
        $tname = [string](Get-WsOption $t 'name' '')
        if (-not (Test-WsTaskName $tname)) {
            $errors.Add("${where}: name '$tname' must be 1-40 letters, digits, '.', '_' or '-', start with a letter or digit, and not be a reserved Windows name like con or nul")
        } else {
            $where = "task '$tname'"
            $lower = $tname.ToLowerInvariant()
            if ($seen.ContainsKey($lower)) { $errors.Add("task name '$tname' is used twice") }
            $seen[$lower] = $true
        }
        $agentName = Get-WsOption $t 'agent' $defaultAgent
        $command = Get-WsOption $t 'command' $null
        if (-not $agentName -and -not $command) { $errors.Add("${where}: set 'agent' (claude, codex, gemini, copilot, cursor, aider, opencode, shell, demo or a command line) or 'command'") ; $agentName = 'shell' }
        if (-not $agentName) { $agentName = 'custom' }
        $spec = Resolve-WsAgentSpec ([string]$agentName) $userAgents $errors $where
        if ($null -ne $command) {
            $spec.command = ConvertTo-WsStringArray $command "$where.command" $errors
            if (-not $t.Contains('agent') -and -not $defaultAgent) { $spec.name = if ($spec.command.Count -gt 0) { [IO.Path]::GetFileNameWithoutExtension($spec.command[0]) } else { 'shell' } }
        }
        $hooks = [string](Get-WsOption $t 'hooks' $spec.hooks)
        if ($script:WsHookKinds -notcontains $hooks) { $errors.Add("${where}: hooks must be one of: $($script:WsHookKinds -join ', ')"); $hooks = 'none' }
        $taskArgs = ConvertTo-WsStringArray (Get-WsOption $t 'args' @()) "$where.args" $errors

        $promptText = Get-WsOption $t 'prompt' $null
        $promptFile = Get-WsOption $t 'promptFile' $null
        if ($null -ne $promptText -and $null -ne $promptFile) { $errors.Add("${where}: use either 'prompt' or 'promptFile', not both") }
        if ($null -ne $promptFile) {
            $promptFile = Get-WsFullPath ([string]$promptFile) $configDir
            if (-not (Test-Path -LiteralPath $promptFile -PathType Leaf)) { $errors.Add("${where}: promptFile not found: $promptFile") }
        }
        if ($null -ne $promptText) { $promptText = [string]$promptText }

        $branch = [string](Get-WsOption $t 'branch' ($branchPrefix + $tname))
        $envTask = [ordered]@{}
        foreach ($k in @($envAll.Keys)) { $envTask[$k] = [string]$envAll[$k] }
        $envIn = Get-WsOption $t 'env' ([ordered]@{})
        if ($envIn -is [System.Collections.IDictionary]) { foreach ($k in @($envIn.Keys)) { $envTask[$k] = [string]$envIn[$k] } }
        else { $errors.Add("${where}: env must be an object of strings") }
        $color = [string](Get-WsOption $t 'color' $script:WsTabColors[$i % $script:WsTabColors.Count])
        if ($color -notmatch '^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$') { $errors.Add("${where}: color must look like #RRGGBB"); $color = $script:WsTabColors[0] }
        $copyMore = ConvertTo-WsStringArray (Get-WsOption $t 'copy' @()) "$where.copy" $errors
        $copyTask = @($copyAll) + @($copyMore)

        $tasks.Add([ordered]@{
            name       = $tname
            agent      = $spec.name
            command    = @($spec.command)
            agentArgs  = @($spec.args)
            args       = @($taskArgs)
            promptArgs = @($spec.prompt)
            hooks      = $hooks
            prompt     = $promptText
            promptFile = $promptFile
            branch     = $branch
            worktree   = Join-Path $worktreeRoot $tname
            env        = $envTask
            color      = $color
            copy       = @($copyTask | Select-Object -Unique)
            profile    = [string](Get-WsOption $t 'profile' (Get-WsOption $data 'profile' ''))
        })
        $i++
    }

    if ($errors.Count -gt 0) {
        $msg = "{0} has {1} problem(s):`n  - {2}" -f $Path, $errors.Count, ($errors -join "`n  - ")
        throw $msg
    }

    $window = [string](Get-WsOption $data 'window' ('winsquad-' + $name))
    return [ordered]@{
        path         = Get-WsFullPath $Path
        name         = $name
        base         = Get-WsOption $data 'base' $null
        worktreeRoot = $worktreeRoot
        layout       = $layout
        panesPerTab  = [int]$panes
        terminal     = $terminal
        window       = $window
        shell        = $shell
        noProfile    = [bool](Get-WsOption $data 'noProfile' $false)
        toast        = $toast
        events       = @($events)
        tasks        = $tasks.ToArray()
    }
}

function New-WsConfigTemplate([string]$Name, [string[]]$Agents) {
    if (-not $Agents -or $Agents.Count -eq 0) { $Agents = @('claude', 'codex') }
    $a1 = $Agents[0]
    $a2 = if ($Agents.Count -gt 1) { $Agents[1] } else { $Agents[0] }
    $lines = @(
        '// winsquad.json: one task per coding agent. Each task gets its own git',
        '// worktree and branch, and its own Windows Terminal pane.',
        '// Docs: https://github.com/vladtarrow/winsquad#config',
        '{',
        '  "$schema": "https://raw.githubusercontent.com/vladtarrow/winsquad/main/schema/winsquad.schema.json",',
        ('  "name": "{0}",' -f $Name),
        '  // "base": "main",        // branch the task branches start from (default: current branch)',
        '  // "copy": [".env"],      // untracked files to copy into every worktree',
        '  // "layout": "grid",      // "grid" (up to panesPerTab panes per tab) or "tabs"',
        '  "tasks": [',
        '    {',
        '      "name": "api",',
        ('      "agent": "{0}",' -f $a1),
        '      "prompt": "Add input validation to the signup endpoint and cover it with tests."',
        '    },',
        '    {',
        '      "name": "docs",',
        ('      "agent": "{0}",' -f $a2),
        '      "prompt": "Update the README so the setup steps match the current scripts."',
        '    }',
        '  ]',
        '}'
    )
    return ($lines -join "`n") + "`n"
}
