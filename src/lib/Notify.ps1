# `winsquad notify`: called by agent hooks. Records the event for
# `winsquad status` and shows a Windows toast. It must never fail loudly,
# never print to stdout (Claude Code feeds some hook output back to the
# model) and never block the agent.

$script:WsAppId = 'winsquad'
$script:WsClaudeQuietTypes = @('auth_success', 'elicitation_complete', 'elicitation_response', 'quota_auto_resume_fired', 'quota_auto_resume_stale', 'quota_auto_resume_disabled')

function Get-WsPayloadValue($Payload, [string[]]$Keys) {
    if (-not ($Payload -is [System.Collections.IDictionary])) { return $null }
    foreach ($k in $Keys) {
        if ($Payload.Contains($k) -and $null -ne $Payload[$k] -and [string]$Payload[$k] -ne '') { return [string]$Payload[$k] }
    }
    return $null
}

function Read-WsHookPayload([string[]]$Positionals, [switch]$NoStdin) {
    # Claude Code, Gemini CLI and Copilot CLI send JSON on stdin; Codex
    # appends it as the last argument.
    $text = $null
    foreach ($p in @($Positionals)) { if ($p -and $p.TrimStart().StartsWith('{')) { $text = $p } }
    if (-not $text -and -not $NoStdin) {
        $redirected = $false
        try { $redirected = [Console]::IsInputRedirected } catch { }
        if ($redirected) {
            try {
                # Raw bytes as UTF-8: [Console]::In would decode with the
                # console code page (cp866/cp437) and garble non-ASCII text.
                $stdin = [Console]::OpenStandardInput()
                $ms = New-Object System.IO.MemoryStream
                $copy = $stdin.CopyToAsync($ms)
                if ($copy.Wait(1500)) { $text = $script:WsUtf8.GetString($ms.ToArray()) }
            } catch { }
        }
    }
    if ($text) { $text = $text.TrimStart([char]0xFEFF) }
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    try { return ConvertFrom-WsJson $text } catch { return $null }
}

function Get-WsEventDecision {
    # Pure: what happened, and is it worth a toast?
    # Returns @{ kind = waiting|done|working|exit|info; toast = bool; reason }
    param([string]$Event, $Payload, $LastToast, [datetime]$Now)
    $kind = $Event
    $hookEvent = Get-WsPayloadValue $Payload @('hook_event_name')
    $type = Get-WsPayloadValue $Payload @('notification_type')
    if (-not $kind) {
        if ($hookEvent -eq 'Stop' -or $hookEvent -eq 'AfterAgent') { $kind = 'done' }
        elseif ($hookEvent -eq 'Notification') { $kind = 'waiting' }
        elseif ((Get-WsPayloadValue $Payload @('type')) -eq 'agent-turn-complete') { $kind = 'done' }
        else { $kind = 'waiting' }
    }
    if (@('waiting', 'done', 'working', 'exit', 'info') -notcontains $kind) { $kind = 'info' }
    $toast = @('waiting', 'done', 'exit') -contains $kind
    $reason = ''
    if ($type -and $script:WsClaudeQuietTypes -contains $type) {
        $kind = 'info'; $toast = $false; $reason = "quiet notification type $type"
    }
    if ($type -eq 'idle_prompt' -or $type -eq 'agent_completed') {
        # Claude sends idle_prompt about a minute after a finished turn: the
        # user already got the "finished its turn" toast for that.
        $kind = 'done'
        if ($LastToast) {
            $t = ConvertFrom-WsIsoTime $LastToast.time
            if ($t -and ($Now - $t).TotalMinutes -lt 10) { $toast = $false; $reason = 'already notified' }
        }
    }
    if ($kind -eq 'waiting' -and $LastToast -and $LastToast.kind -eq 'done') {
        # Copilot sends `notification` right after `agentStop`.
        $t = ConvertFrom-WsIsoTime $LastToast.time
        if ($t -and ($Now - $t).TotalSeconds -lt 5 -and -not $type) { $toast = $false; $reason = 'duplicate of the finished-turn toast' }
    }
    return [ordered]@{ kind = $kind; toast = $toast; reason = $reason }
}

function Get-WsEventText {
    # Pure: toast title and body.
    param([string]$Kind, [string]$Task, [string]$Agent, $Payload, [string]$Message, $ExitCode)
    if (-not $Agent) { $Agent = 'agent' }
    $detail = $Message
    if (-not $detail) { $detail = Get-WsPayloadValue $Payload @('message') }
    if (-not $detail) { $detail = Get-WsPayloadValue $Payload @('last_assistant_message', 'last-assistant-message', 'prompt_response') }
    $detail = Get-WsFirstLine $detail 160
    switch ($Kind) {
        'waiting' { $title = "$Task - $Agent is waiting for you"; if (-not $detail) { $detail = 'It needs your input or a permission.' } }
        'done' { $title = "$Task - $Agent finished its turn"; if (-not $detail) { $detail = 'It is waiting for your next message.' } }
        'exit' {
            $title = "$Task - $Agent exited"
            if ($null -ne $ExitCode) { $title = "$Task - $Agent exited (code $ExitCode)" }
            if (-not $detail) {
                $detail = "$Agent exited. The pane is now a shell in the worktree."
                if ($null -ne $ExitCode) { $detail = "$Agent exited with code $ExitCode. The pane is now a shell in the worktree." }
            }
        }
        default { $title = "$Task - $Agent"; if (-not $detail) { $detail = $Kind } }
    }
    return [ordered]@{ title = $title; body = $detail }
}

function Get-WsToastXml([string]$Title, [string]$Body, [string]$Attribution) {
    $e = { param($s) [Security.SecurityElement]::Escape([string]$s) }
    $attr = ''
    if ($Attribution) { $attr = '<text placement="attribution">' + (& $e $Attribution) + '</text>' }
    return ('<toast><visual><binding template="ToastGeneric"><text>{0}</text><text>{1}</text>{2}</binding></visual><audio src="ms-winsoundevent:Notification.Default"/></toast>' -f (& $e $Title), (& $e $Body), $attr)
}

function Register-WsToastAppId {
    # Toasts from scripts need a registered AppUserModelID. One per-user
    # registry key (no admin rights): HKCU\Software\Classes\AppUserModelId\winsquad
    $key = 'HKCU:\Software\Classes\AppUserModelId\' + $script:WsAppId
    $icon = Join-Path (Join-Path (Get-WsRoot) 'assets') 'winsquad.png'
    $current = $null
    if (Test-Path -LiteralPath $key) { $current = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue }
    if (-not $current) { New-Item -Path $key -Force | Out-Null }
    if (-not $current -or $current.DisplayName -ne 'winsquad') {
        New-ItemProperty -LiteralPath $key -Name 'DisplayName' -Value 'winsquad' -PropertyType String -Force | Out-Null
    }
    if ((Test-Path -LiteralPath $icon) -and (-not $current -or $current.IconUri -ne $icon)) {
        New-ItemProperty -LiteralPath $key -Name 'IconUri' -Value $icon -PropertyType String -Force | Out-Null
    }
}

function Show-WsToast {
    param([string]$Title, [string]$Body, [string]$Attribution, [string]$Tag = 'winsquad', [string]$Group = 'winsquad')
    if (-not $script:WsIsWindows) {
        $ns = Get-Command notify-send -ErrorAction SilentlyContinue
        if ($ns) { & $ns.Source --app-name=winsquad $Title $Body 2>$null | Out-Null; return $true }
        return $false
    }
    if ($PSVersionTable.PSEdition -eq 'Core') {
        # WinRT interop needs Windows PowerShell 5.1; hand the toast over.
        $payload = ConvertTo-WsJson ([ordered]@{ title = $Title; body = $Body; attribution = $Attribution; tag = $Tag; group = $Group }) -Compress
        $b64 = [Convert]::ToBase64String($script:WsUtf8.GetBytes($payload))
        $r = Invoke-WsProcess -FilePath 'powershell.exe' -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Get-WsEntryScript), '__toast', $b64)
        return ($r.ExitCode -eq 0)
    }
    Register-WsToastAppId
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml((Get-WsToastXml $Title $Body $Attribution))
    $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
    $toast.Tag = $Tag
    $toast.Group = $Group
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($script:WsAppId).Show($toast)
    return $true
}

function Remove-WsToasts([string]$Squad, [string[]]$Tasks) {
    # Clears a task's toasts from the Action Center (used by `clean`).
    if (-not $script:WsIsWindows -or $PSVersionTable.PSEdition -eq 'Core') { return }
    try {
        $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        $history = [Windows.UI.Notifications.ToastNotificationManager]::History
        foreach ($t in $Tasks) { $history.Remove((Get-WsShortHash ($Squad + '/' + $t) 16), 'winsquad', $script:WsAppId) }
    } catch { }
}

function Get-WsToastSetting {
    # 'Enabled', 'DisabledForUser', ... or $null when unknown.
    if (-not $script:WsIsWindows -or $PSVersionTable.PSEdition -eq 'Core') { return $null }
    try {
        Register-WsToastAppId
        $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        $n = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($script:WsAppId)
        $names = @('Enabled', 'DisabledForApplication', 'DisabledForUser', 'DisabledByGroupPolicy', 'DisabledByManifest')
        $i = [int]$n.Setting
        if ($i -ge 0 -and $i -lt $names.Count) { return $names[$i] }
        return [string]$i
    } catch { return $null }
}

function Invoke-WsNotify {
    # Never throws. Returns the event record (for tests), or $null.
    param(
        [string]$Agent,
        [string]$Task,
        [string]$Event,
        [string]$Message,
        [string]$Squad,
        [string[]]$Positionals,
        $Payload,
        [switch]$NoToast
    )
    try {
        # Only Claude Code, Gemini CLI and Copilot CLI send a payload on stdin.
        $stdinAgents = @('claude', 'gemini', 'copilot')
        if ($null -eq $Payload) { $Payload = Read-WsHookPayload $Positionals -NoStdin:($Agent -and $stdinAgents -notcontains $Agent) }
        if (-not $Task) { $Task = $env:WINSQUAD_TASK }
        $squadDir = $env:WINSQUAD_HOME
        if ($Squad -and $squadDir -and (Split-Path -Leaf $squadDir) -ne $Squad) { $squadDir = $null }
        $cwd = Get-WsPayloadValue $Payload @('cwd')
        if (-not $cwd -or -not (Test-Path -LiteralPath $cwd)) { $cwd = (Get-Location).ProviderPath }
        if (-not $squadDir -or -not (Test-Path -LiteralPath $squadDir)) {
            $repo = Get-WsRepo $cwd
            if ($Squad) { $squadDir = Get-WsSquadDir $repo.commonDir $Squad }
            else {
                $found = Find-WsTaskByPath $repo.commonDir $cwd
                if ($found) { $squadDir = $found.squadDir; if (-not $Task) { $Task = $found.task } }
                else {
                    $names = Get-WsSquadNames $repo.commonDir
                    if ($names.Count -eq 1) { $squadDir = Get-WsSquadDir $repo.commonDir $names[0] }
                }
            }
        }
        if (-not $squadDir -or -not $Task) { return $null }
        $state = Read-WsState $squadDir
        $taskRec = if ($state) { Get-WsStateTask $state $Task } else { $null }
        if (-not $Agent -and $taskRec) { $Agent = $taskRec.agent }
        $now = Get-WsUtcNow
        $lastToast = Get-WsLastToast $squadDir $Task
        $decision = Get-WsEventDecision -Event $Event -Payload $Payload -LastToast $lastToast -Now $now
        $exitCode = Get-WsPayloadValue $Payload @('exit_code')
        $text = Get-WsEventText -Kind $decision.kind -Task $Task -Agent $Agent -Payload $Payload -Message $Message -ExitCode $exitCode
        $record = [ordered]@{
            time    = ConvertTo-WsIsoTime $now
            task    = $Task
            agent   = $Agent
            kind    = $decision.kind
            title   = $text.title
            message = $text.body
            source  = (Get-WsPayloadValue $Payload @('hook_event_name', 'type'))
        }
        Write-WsEvent -SquadDir $squadDir -Task $Task -EventRecord $record
        $events = @($script:WsNotifyEvents)
        $toastOn = $true
        if ($state -and $state.Contains('notify')) {
            $toastOn = [bool]$state.notify.toast
            $events = @($state.notify.events)
        }
        $want = $decision.toast -and $toastOn -and ($events -contains $decision.kind) -and -not $NoToast -and -not $env:WINSQUAD_NO_TOAST
        $record['toast'] = $false
        if ($want) {
            $squadName = Split-Path -Leaf $squadDir
            $tag = Get-WsShortHash ($squadName + '/' + $Task) 16
            $shown = Show-WsToast -Title $text.title -Body $text.body -Attribution ('winsquad: ' + $squadName) -Tag $tag
            if ($shown) {
                $record['toast'] = $true
                Write-WsJsonFile (Join-Path (Get-WsTaskDir $squadDir $Task) 'last-toast.json') ([ordered]@{ time = $record.time; kind = $decision.kind })
            }
        }
        return $record
    } catch {
        if ($env:WINSQUAD_DEBUG) { [Console]::Error.WriteLine('winsquad notify: ' + $_.Exception.Message) }
        return $null
    }
}
