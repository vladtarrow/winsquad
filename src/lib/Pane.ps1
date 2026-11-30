# What runs inside each pane: set up the environment, start the agent,
# report when it exits, then leave a normal shell in the worktree.

function Get-WsPaneInvocation {
    # Pure: the final argv for the agent from a launch spec.
    # Returns @{ exe; args; promptMode = arg|file|none; note }
    param($Spec, [string]$PromptText, [string]$ResolvedPath)
    $cmd = @($Spec.command)
    $result = [ordered]@{ exe = $null; args = @(); promptMode = 'none'; note = '' }
    if ($cmd.Count -eq 0) { return $result }
    $result.exe = $cmd[0]
    $argv = New-Object System.Collections.Generic.List[string]
    foreach ($a in @($cmd | Select-Object -Skip 1)) { $argv.Add([string]$a) }
    foreach ($a in @($Spec.args)) { $argv.Add([string]$a) }
    $hasPrompt = -not [string]::IsNullOrWhiteSpace($PromptText)
    $templ = @($Spec.promptArgs)
    if ($hasPrompt -and $templ.Count -gt 0) {
        $usesText = ($templ | Where-Object { $_.Contains('{prompt}') }).Count -gt 0
        $text = $PromptText.TrimEnd()
        $isBatch = $false
        if ($ResolvedPath) { $isBatch = @('.cmd', '.bat') -contains [IO.Path]::GetExtension($ResolvedPath).ToLowerInvariant() }
        $result.promptMode = 'arg'
        if ($usesText -and $isBatch -and -not (Test-WsCmdSafeArgument $text)) {
            # cmd.exe would mangle (or execute parts of) the prompt: point
            # the agent at the file instead.
            $text = 'Your task is in the file .winsquad/prompt.md in this folder. Read it and do it.'
            $result.promptMode = 'file'
            $result.note = 'the agent is a .cmd/.bat file, so the prompt is passed as a pointer to .winsquad/prompt.md'
        }
        foreach ($a in $templ) {
            $argv.Add(($a.Replace('{prompt}', $text).Replace('{promptFile}', [string]$Spec.promptFile)))
        }
    } elseif ($hasPrompt) {
        $result.note = 'this agent takes no starting prompt from winsquad; the prompt is in .winsquad/prompt.md'
    }
    $result.args = $argv.ToArray()
    return $result
}

function Start-WinSquadPane {
    param([Parameter(Mandatory = $true)][string]$SquadDir, [Parameter(Mandatory = $true)][string]$Task)
    $taskDir = Get-WsTaskDir $SquadDir $Task
    $spec = Read-WsJsonFile (Join-Path $taskDir 'launch.json')
    if (-not $spec) { Write-WsLine "winsquad: no launch spec for task '$Task' in $SquadDir" 'Red'; return }

    if (Test-Path -LiteralPath $spec.worktree) { Set-Location -LiteralPath $spec.worktree }
    $env:WINSQUAD = '1'
    $env:WINSQUAD_TASK = $spec.task
    $env:WINSQUAD_SQUAD = $spec.squad
    $env:WINSQUAD_HOME = $SquadDir
    $env:WINSQUAD_BRANCH = $spec.branch
    if ($spec.env -is [System.Collections.IDictionary]) {
        foreach ($k in $spec.env.Keys) { [Environment]::SetEnvironmentVariable([string]$k, [string]$spec.env[$k], 'Process') }
    }
    try { $Host.UI.RawUI.WindowTitle = $spec.title } catch { }

    $started = (Get-Process -Id $PID).StartTime.ToUniversalTime()
    Write-WsJsonFile (Join-Path $taskDir 'pane.json') ([ordered]@{ pid = $PID; started = (ConvertTo-WsIsoTime $started); edition = $PSVersionTable.PSEdition })

    # Keep a "[task]" prefix on the prompt once the agent has exited.
    $global:WsOriginalPrompt = $function:prompt
    function global:prompt {
        $inner = if ($global:WsOriginalPrompt) { & $global:WsOriginalPrompt } else { "PS $($executionContext.SessionState.Path.CurrentLocation)> " }
        return "[$env:WINSQUAD_TASK] $inner"
    }

    Write-WsLine ("winsquad | task {0} | agent {1} | branch {2}" -f $spec.task, $spec.agent, $spec.branch) 'Cyan'
    Write-WsLine ("worktree {0}" -f $spec.worktree) 'DarkGray'
    if ($spec.hookNote -and $spec.hookNote -ne 'none') { Write-WsLine ("notifications: {0}" -f $spec.hookNote) 'DarkGray' }

    $promptText = $null
    if ($spec.promptFile -and (Test-Path -LiteralPath $spec.promptFile)) { $promptText = Read-WsTextFile $spec.promptFile }
    if (@($spec.command).Count -eq 0) {
        Write-WsLine 'this pane is a shell in the worktree (no agent configured)' 'DarkGray'
        return
    }
    $exe = @($spec.command)[0]
    $resolved = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $resolved) {
        Write-WsLine ("winsquad: '{0}' was not found on PATH. Install it, then start it here by hand." -f $exe) 'Red'
        Invoke-WsNotify -Agent $spec.agent -Task $spec.task -Event 'exit' -Message ("{0} was not found on PATH" -f $exe) -Payload ([ordered]@{ exit_code = 127 }) | Out-Null
        return
    }
    $path = $null
    if ($resolved.CommandType -eq 'Application' -or $resolved.CommandType -eq 'ExternalScript') { $path = $resolved.Source }
    $inv = Get-WsPaneInvocation -Spec $spec -PromptText $promptText -ResolvedPath $path
    if ($inv.note) { Write-WsLine ("note: {0}" -f $inv.note) 'Yellow' }
    $shown = @($inv.args | ForEach-Object { if ($_.Length -gt 60) { $_.Substring(0, 57) + '...' } else { $_ } } | ForEach-Object { ConvertTo-WsQuotedArgument ($_ -replace "`r?`n", ' ') })
    Write-WsLine ('> {0} {1}' -f $exe, ($shown -join ' ')) 'DarkGray'
    Write-WsLine ''

    $native = $inv.args
    if ($path) { $native = ConvertTo-WsNativeArguments $inv.args $path }
    $code = $null
    $stopFile = Join-Path $taskDir 'stop'
    try {
        if ($resolved.CommandType -eq 'Application' -or $resolved.CommandType -eq 'ExternalScript') {
            & $resolved.Source @native
        } else {
            & $exe @native
        }
        $code = $LASTEXITCODE
    } finally {
        if ($null -eq $code) { $code = $LASTEXITCODE }
        if (Test-Path -LiteralPath $stopFile) {
            # `winsquad down` stopped the agent: exit 0 so the pane closes.
            [Environment]::Exit(0)
        }
        Invoke-WsNotify -Agent $spec.agent -Task $spec.task -Event 'exit' -Payload ([ordered]@{ exit_code = $code }) | Out-Null
        Write-WsLine ''
        Write-WsLine ("winsquad: {0} exited with code {1}. This pane is now a shell in {2}." -f $exe, $code, $spec.worktree) 'Cyan'
    }
}
