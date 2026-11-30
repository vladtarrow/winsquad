# Pure-function tests: JSON, quoting, config, layout, hooks, notify, pane.

# Reference parser: how the C runtime (2008+), Node, Python, Rust and Zig
# split a Windows command line into argv.
function Split-TestMsvcrt([string]$Line) {
    $out = New-Object System.Collections.Generic.List[string]
    $i = 0; $n = $Line.Length
    while ($i -lt $n) {
        while ($i -lt $n -and ($Line[$i] -eq [char]32 -or $Line[$i] -eq [char]9)) { $i++ }
        if ($i -ge $n) { break }
        $sb = New-Object System.Text.StringBuilder
        $inQ = $false
        while ($i -lt $n) {
            $c = $Line[$i]
            if (-not $inQ -and ($c -eq [char]32 -or $c -eq [char]9)) { break }
            if ($c -eq [char]92) {
                $k = 0
                while (($i + $k) -lt $n -and $Line[$i + $k] -eq [char]92) { $k++ }
                if (($i + $k) -lt $n -and $Line[$i + $k] -eq [char]34) {
                    [void]$sb.Append([char]92, [int][Math]::Floor($k / 2))
                    if ($k % 2 -eq 1) { [void]$sb.Append([char]34); $i += $k + 1 } else { $i += $k }
                } else { [void]$sb.Append([char]92, $k); $i += $k }
                continue
            }
            if ($c -eq [char]34) {
                if ($inQ -and ($i + 1) -lt $n -and $Line[$i + 1] -eq [char]34) { [void]$sb.Append([char]34); $i += 2; continue }
                $inQ = -not $inQ; $i++; continue
            }
            [void]$sb.Append($c); $i++
        }
        $out.Add($sb.ToString())
    }
    return , $out.ToArray()
}

# What Windows PowerShell 5.1 puts on the command line for one argument.
function Get-TestLegacyCommandLine([string]$Arg) {
    if ($Arg.Length -eq 0) { return '' }
    if (Test-WsLegacyNeedQuotes $Arg) { return '"' + $Arg + '"' }
    return $Arg
}

$script:TrickyStrings = @(
    'plain', 'two words', 'say "hi" now', '"all quoted"', 'nospace"quote"', 'ends with backslash\',
    'C:\path with\trailing\\', "multi`nline prompt", 'cmd chars & | < > ^ % ! ( )', "tab`there",
    'a\"b', '\\server\share x', '{"type":"agent-turn-complete","x":"y z"}', '"q" "r"', '-dash-start',
    'back\\"slash', '""', '"', 'x"', ' leading space', 'trailing space ', '\', '\\ "\\ ',
    ('unicode ' + [string][char]0x043F + [char]0x0440 + [char]0x0438 + ' ' + [char]0x4F60 + [char]0x597D)
)

Describe 'JSON' {
    It 'strips comments and trailing commas but not string contents' {
        $src = "// head`n{`n  `"a`": `"http://x//y`", /* c */ `"b`": [1, 2,], // tail`n  `"c`": `"/* not */`",`n}"
        $obj = ConvertFrom-WsJson (Remove-WsJsonComments $src)
        Assert-Equal 'http://x//y' $obj.a
        Assert-Equal 2 @($obj.b).Count
        Assert-Equal '/* not */' $obj.c
    }
    It 'keeps escaped quotes inside strings' {
        $obj = ConvertFrom-WsJson (Remove-WsJsonComments '{"a": "say \"hi\" // x"}')
        Assert-Equal 'say "hi" // x' $obj.a
    }
    It 'reports an unterminated block comment' {
        Assert-Throws { Remove-WsJsonComments '{ /* oops ' } 'unterminated'
    }
    It 'writes deterministic, round-trippable JSON' {
        $h = [ordered]@{ s = "q`"b\n`ttab"; n = 3; f = 0.5; t = $true; z = $null; a = @(1, 'x'); e = @(); o = [ordered]@{} }
        $json = ConvertTo-WsJson $h -Compress
        Assert-Equal '{"s":"q\"b\\n\ttab","n":3,"f":0.5,"t":true,"z":null,"a":[1,"x"],"e":[],"o":{}}' $json
        $back = ConvertFrom-WsJson $json
        Assert-Equal $h.s $back.s
        Assert-Equal 2 @($back.a).Count
    }
    It 'keeps one-element arrays as arrays' {
        $back = ConvertFrom-WsJson '{"a":["only"]}'
        Assert-True ($back.a -is [array]) 'a is an array'
        Assert-Equal 1 $back.a.Count
    }
    It 'formats numbers with a dot whatever the culture' {
        $old = [Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('ru-RU')
            Assert-Equal '0.5' (Format-WsNumber 0.5)
            Assert-Equal '0.667' (Format-WsNumber (2 / 3))
            Assert-Equal '{"x":1.25}' (ConvertTo-WsJson ([ordered]@{ x = 1.25 }) -Compress)
        } finally { [Threading.Thread]::CurrentThread.CurrentCulture = $old }
    }
}

Describe 'Quoting' {
    It 'quotes like the C runtime expects' {
        foreach ($s in $script:TrickyStrings + @('')) {
            $parsed = Split-TestMsvcrt (ConvertTo-WsQuotedArgument $s)
            Assert-Equal 1 $parsed.Count "argument count for <$s>"
            Assert-Equal $s $parsed[0] 'round trip'
        }
    }
    It 'joins a wt.exe command line with bare semicolons' {
        Assert-Equal 'new-tab -d "C:\a b" ; split-pane' (Join-WsCommandLine @('new-tab', '-d', 'C:\a b', ';', 'split-pane'))
    }
    It 'survives Windows PowerShell 5.1 legacy argument passing' {
        foreach ($s in $script:TrickyStrings) {
            $line = Get-TestLegacyCommandLine (ConvertTo-WsLegacyArgument $s)
            $parsed = Split-TestMsvcrt $line
            Assert-Equal 1 $parsed.Count "argument count for <$s> via <$line>"
            Assert-Equal $s $parsed[0] "round trip via <$line>"
        }
    }
    It 'survives legacy passing for random strings' {
        $rng = New-Object Random 42
        $alphabet = @('a', ' ', '"', '\', 'b', "`t", 'c')
        for ($n = 0; $n -lt 400; $n++) {
            $len = $rng.Next(1, 9)
            $s = -join (1..$len | ForEach-Object { $alphabet[$rng.Next(0, $alphabet.Count)] })
            $parsed = Split-TestMsvcrt (Get-TestLegacyCommandLine (ConvertTo-WsLegacyArgument $s))
            Assert-Equal 1 $parsed.Count "count for <$s>"
            Assert-Equal $s $parsed[0] "random <$s>"
        }
    }
    It 'shows that unescaped quotes really break under 5.1' {
        $parsed = Split-TestMsvcrt (Get-TestLegacyCommandLine 'say "hi" now')
        Assert-True ($parsed[0] -ne 'say "hi" now') 'raw passing mangles quotes'
    }
    It 'splits command strings with quotes and keeps backslashes' {
        Assert-Equal @('claude', '--model', 'opus') (Split-WsCommandString 'claude --model opus')
        Assert-Equal @('C:\Program Files\x\agent.exe', '--flag', 'a b') (Split-WsCommandString '"C:\Program Files\x\agent.exe" --flag ''a b''')
        Assert-Equal @() (Split-WsCommandString '   ')
        Assert-Throws { Split-WsCommandString 'a "b' } 'unclosed'
    }
    It 'flags arguments cmd.exe would re-parse' {
        Assert-True (Test-WsCmdSafeArgument 'Fix the login bug, add tests: now.') 'plain text is safe'
        foreach ($bad in @('a & b', '50%', 'say "x"', "two`nlines", 'a|b', 'x^y', '(x)')) { Assert-False (Test-WsCmdSafeArgument $bad) "<$bad>" }
    }
    It 'quotes for POSIX sh and TOML' {
        Assert-Equal 'plain/path' (ConvertTo-WsShellQuoted 'plain/path')
        Assert-Equal "'a b'" (ConvertTo-WsShellQuoted 'a b')
        Assert-Equal "'it'\''s'" (ConvertTo-WsShellQuoted "it's")
        Assert-Equal "'C:/a b/x.ps1'" (ConvertTo-WsTomlString 'C:/a b/x.ps1')
        Assert-Equal '"it''s \"q\""' (ConvertTo-WsTomlString 'it''s "q"')
    }
}

Describe 'Config' {
    $dir = New-TestDir 'wscfg'
    $repo = Join-Path $dir 'myapp'
    New-Item -ItemType Directory -Path $repo | Out-Null
    $cfgPath = Join-Path $repo 'winsquad.json'
    [IO.File]::WriteAllText((Join-Path $repo 'task.md'), "Do the thing.`n")

    It 'applies defaults and presets' {
        [IO.File]::WriteAllText($cfgPath, @'
// comment
{
  "tasks": [
    { "name": "api", "agent": "claude", "prompt": "Add tests" },
    { "name": "ui", "agent": "codex", "promptFile": "task.md", "args": ["--model", "o4"] },
    { "name": "g", "agent": "gemini" },
    { "name": "x", "agent": "my-agent --fast", },
  ],
}
'@)
        $c = Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo
        Assert-Equal 'myapp' $c.name
        Assert-Equal 'winsquad-myapp' $c.window
        Assert-Equal (Join-Path $dir 'myapp.winsquad') $c.worktreeRoot
        Assert-Equal 4 $c.tasks.Count
        $api = $c.tasks[0]
        Assert-Equal 'squad/api' $api.branch
        Assert-Equal @('claude') $api.command
        Assert-Equal @('{prompt}') $api.promptArgs
        Assert-Equal 'claude' $api.hooks
        Assert-Equal (Join-Path (Join-Path $dir 'myapp.winsquad') 'api') $api.worktree
        Assert-Equal (Join-Path $repo 'task.md') $c.tasks[1].promptFile
        Assert-Equal @('--model', 'o4') $c.tasks[1].args
        Assert-Equal @('-i', '{prompt}') $c.tasks[2].promptArgs
        Assert-Equal @('my-agent', '--fast') $c.tasks[3].command
        Assert-Equal 'my-agent' $c.tasks[3].agent
        Assert-Equal 'none' $c.tasks[3].hooks
        Assert-True ($c.tasks[0].color -ne $c.tasks[1].color) 'tasks get different colors'
    }
    It 'lets agents extend presets' {
        [IO.File]::WriteAllText($cfgPath, '{"agents":{"opus":{"extends":"claude","args":["--model","opus"]}},"tasks":[{"name":"a","agent":"opus"}]}')
        $c = Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo
        Assert-Equal @('claude') $c.tasks[0].command
        Assert-Equal @('--model', 'opus') $c.tasks[0].agentArgs
        Assert-Equal 'claude' $c.tasks[0].hooks
        Assert-Equal 'opus' $c.tasks[0].agent
    }
    It 'reports every problem at once' {
        [IO.File]::WriteAllText($cfgPath, '{"layout":"spiral","bogus":1,"tasks":[{"name":"a b","agent":"claude"},{"name":"ok","agent":"claude","prompt":"x","promptFile":"nope.md"},{"name":"OK","agent":"claude"},{"name":"c"}]}')
        $err = $null
        try { Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo | Out-Null } catch { $err = $_.Exception.Message }
        Assert-Match 'layout must be one of' $err
        Assert-Match "unknown setting 'bogus'" $err
        Assert-Match "name 'a b'" $err
        Assert-Match 'either .prompt. or .promptFile.' $err
        Assert-Match 'promptFile not found' $err
        Assert-Match "task name 'OK' is used twice" $err
        Assert-Match "task 'c': set 'agent'" $err
    }
    It 'rejects an empty task list and bad JSON' {
        [IO.File]::WriteAllText($cfgPath, '{"tasks": []}')
        Assert-Throws { Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo } 'non-empty list'
        [IO.File]::WriteAllText($cfgPath, '{"tasks": [ }')
        Assert-Throws { Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo } 'invalid JSON'
    }
    It 'writes a starter config that parses' {
        [IO.File]::WriteAllText($cfgPath, (New-WsConfigTemplate 'myapp' @('codex')))
        $c = Get-WsSquadConfig -Path $cfgPath -RepoRoot $repo
        Assert-Equal 2 $c.tasks.Count
        Assert-Equal 'codex' $c.tasks[0].agent
    }
    Remove-TestDir $dir
}

Describe 'Layout' {
    It 'picks grid shapes' {
        Assert-Equal @(1) (Get-WsGridShape 1)
        Assert-Equal @(1, 1) (Get-WsGridShape 2)
        Assert-Equal @(1, 2) (Get-WsGridShape 3)
        Assert-Equal @(2, 2) (Get-WsGridShape 4)
        Assert-Equal @(1, 2, 2) (Get-WsGridShape 5)
        Assert-Equal @(2, 2, 2) (Get-WsGridShape 6)
        Assert-Equal @(2, 2, 3) (Get-WsGridShape 7)
        Assert-Equal @(3, 3, 3) (Get-WsGridShape 9)
    }
    $mk = { param([string]$n) [ordered]@{ task = $n; title = "$n - claude"; dir = "C:\w\$n"; color = '#0078D4'; profile = ''; command = @('powershell.exe', '-File', 'C:\ws\pane.ps1', '-Task', $n) } }
    It 'opens one pane as a single new-tab' {
        $a = New-WsWtArguments -Panes @((& $mk 'a')) -Window 'winsquad-x'
        Assert-Equal '-w winsquad-x new-tab --title "a - claude" --suppressApplicationTitle --tabColor #0078D4 -d C:\w\a powershell.exe -File C:\ws\pane.ps1 -Task a' (Join-WsCommandLine $a)
    }
    It 'builds a 2x2 grid with equal splits' {
        $a = New-WsWtArguments -Panes @((& $mk 'a'), (& $mk 'b'), (& $mk 'c'), (& $mk 'd'))
        $line = Join-WsCommandLine $a
        $steps = @(($line -split ' ; ') | ForEach-Object { ($_ -split ' ')[0..2] -join ' ' })
        Assert-Equal @('new-tab --title "a', 'split-pane -V -s', 'split-pane -H -s', 'move-focus left', 'split-pane -H -s', 'move-focus first') $steps
        # a (top-left), b (bottom-left), c (top-right), d (bottom-right)
        Assert-Match 'split-pane -V -s 0.5 --title "c - claude"' $line
        Assert-Match 'split-pane -H -s 0.5 --title "d - claude"' $line
        Assert-Match 'move-focus left ; split-pane -H -s 0.5 --title "b - claude"' $line
    }
    It 'gives three columns two thirds then a half' {
        $panes = @('a', 'b', 'c', 'd', 'e', 'f') | ForEach-Object { & $mk $_ }
        $line = Join-WsCommandLine (New-WsWtArguments -Panes $panes -PanesPerTab 6)
        Assert-Match 'split-pane -V -s 0.667 --title "c - claude"' $line
        Assert-Match 'split-pane -V -s 0.5 --title "e - claude"' $line
        Assert-Equal 2 ([regex]::Matches($line, 'move-focus left')).Count
    }
    It 'spills extra panes into new tabs and focuses the first tab' {
        $panes = @('a', 'b', 'c', 'd', 'e') | ForEach-Object { & $mk $_ }
        $line = Join-WsCommandLine (New-WsWtArguments -Panes $panes)
        Assert-Equal 2 ([regex]::Matches($line, 'new-tab')).Count
        Assert-Match '; new-tab --title "e - claude"' $line
        Assert-Match '; focus-tab -t 0$' $line
    }
    It 'uses one tab per task in tabs layout' {
        $panes = @('a', 'b', 'c') | ForEach-Object { & $mk $_ }
        $line = Join-WsCommandLine (New-WsWtArguments -Panes $panes -Layout 'tabs')
        Assert-Equal 3 ([regex]::Matches($line, 'new-tab')).Count
        Assert-False ($line -match 'split-pane') 'no splits'
    }
    It 'refuses paths wt.exe would split' {
        $p = & $mk 'a'
        $p.dir = 'C:\odd;dir'
        Assert-Throws { New-WsWtArguments -Panes @($p) } "contains ';'"
    }
    It 'cleans titles' {
        Assert-Equal 'a b  c' (ConvertTo-WsWtTitle 'a;b "c"')
    }
    It 'builds tmux commands' {
        $panes = @('a', 'b') | ForEach-Object { $p = & $mk $_; $p.dir = "/w/$_"; $p.command = @('pwsh', '-File', '/ws/pane.ps1', '-Task', $_); $p }
        $cmds = New-WsTmuxCommands -Panes $panes -Session 'winsquad-x'
        Assert-Equal @('tmux', 'new-session', '-d', '-s', 'winsquad-x', '-n', 'squad-1', '-c', '/w/a', 'pwsh -File /ws/pane.ps1 -Task a') $cmds[0]
        Assert-Equal @('tmux', 'split-window', '-t', 'winsquad-x:squad-1', '-c', '/w/b', 'pwsh -File /ws/pane.ps1 -Task b') $cmds[1]
        Assert-Equal @('tmux', 'select-layout', '-t', 'winsquad-x:squad-1', 'tiled') $cmds[2]
    }
    It 'builds the pane command' {
        $cmd = Get-WsPaneCommand -PaneScript 'C:\ws\src\pane.ps1' -SquadDir 'C:\r\.git\winsquad\x' -Task 'api'
        if ($script:TestIsWindows) {
            Assert-Equal @('powershell.exe', '-NoLogo', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', 'C:\ws\src\pane.ps1', '-SquadDir', 'C:\r\.git\winsquad\x', '-Task', 'api') $cmd
        } else {
            Assert-Equal 'pwsh' $cmd[0]
        }
        $cmd2 = Get-WsPaneCommand -PaneScript 'p.ps1' -SquadDir 'd' -Task 't' -Shell 'pwsh' -NoProfile
        Assert-Contains $cmd2 '-NoProfile'
        Assert-Match '^pwsh' $cmd2[0]
    }
}

Describe 'Hooks' {
    $entry = 'C:\Tools\winsquad\src\winsquad.ps1'
    It 'builds a hook command that works in cmd, PowerShell and bash' {
        $cmd = Get-WsNotifyCommand -Agent 'claude' -Task 'api' -Event 'waiting' -EntryScript $entry
        if ($script:TestIsWindows) {
            Assert-Equal 'powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "C:/Tools/winsquad/src/winsquad.ps1" notify --agent claude --task api --event waiting' $cmd
        }
        Assert-True (Test-WsOwnHookCommand $cmd) 'marker found'
    }
    It 'merges Claude Code hooks without touching the user''s own' {
        $existing = ConvertFrom-WsJson '{"permissions":{"allow":["Bash(npm test)"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo mine"}]}]}}'
        $s = Get-WsClaudeSettings -Existing $existing -Task 'api' -EntryScript $entry
        Assert-Equal 'Bash(npm test)' $s.permissions.allow[0]
        Assert-Equal 2 @($s.hooks.Stop).Count
        Assert-Equal 'echo mine' $s.hooks.Stop[0].hooks[0].command
        Assert-Match '--event done$' $s.hooks.Stop[1].hooks[0].command
        Assert-Match '--event waiting$' $s.hooks.Notification[0].hooks[0].command
        Assert-Equal 15 $s.hooks.Notification[0].hooks[0].timeout
        $again = Get-WsClaudeSettings -Existing (ConvertFrom-WsJson (ConvertTo-WsJson $s)) -Task 'api' -EntryScript $entry
        Assert-Equal 2 @($again.hooks.Stop).Count 'idempotent'
        Assert-Equal 1 @($again.hooks.Notification).Count 'idempotent'
    }
    It 'writes Gemini CLI hooks with millisecond timeouts' {
        $s = Get-WsGeminiSettings -Existing $null -Task 'g' -EntryScript $entry
        Assert-Equal 15000 $s.hooks.AfterAgent[0].hooks[0].timeout
        Assert-Match '--agent gemini --task g --event done$' $s.hooks.AfterAgent[0].hooks[0].command
        Assert-Match '--event waiting$' $s.hooks.Notification[0].hooks[0].command
    }
    It 'writes Copilot CLI hooks for both shells' {
        $h = Get-WsCopilotHooks -Task 'c' -EntryScript $entry
        Assert-Equal 1 $h.version
        Assert-Match '--event done$' $h.hooks.agentStop[0].powershell
        Assert-Match '^pwsh .*--event done$' $h.hooks.agentStop[0].bash
        Assert-Equal 15 $h.hooks.notification[0].timeoutSec
    }
    It 'passes Codex notify as a TOML array for this run only' {
        $a = Get-WsCodexHookArgs -Task 'x' -EntryScript $entry
        Assert-Equal '-c' $a[0]
        if ($script:TestIsWindows) {
            Assert-Equal "notify=['powershell.exe','-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File','C:/Tools/winsquad/src/winsquad.ps1','notify','--agent','codex','--task','x','--event','done']" $a[1]
        }
    }
    It 'passes aider a notifications command' {
        $a = Get-WsAiderHookArgs -Task 'x' -EntryScript $entry
        Assert-Equal '--notifications' $a[0]
        Assert-Equal '--notifications-command' $a[1]
        Assert-Match 'notify --agent aider --task x --event waiting$' $a[2]
    }
}

Describe 'Notify decisions' {
    $now = [datetime]::UtcNow
    It 'maps Claude hook payloads' {
        $d = Get-WsEventDecision -Event '' -Payload (ConvertFrom-WsJson '{"hook_event_name":"Notification","notification_type":"permission_prompt","message":"Claude needs your permission to use Bash"}') -LastToast $null -Now $now
        Assert-Equal 'waiting' $d.kind
        Assert-True $d.toast 'toast'
        $d = Get-WsEventDecision -Event '' -Payload (ConvertFrom-WsJson '{"hook_event_name":"Stop"}') -LastToast $null -Now $now
        Assert-Equal 'done' $d.kind
    }
    It 'keeps quiet notification types quiet' {
        $d = Get-WsEventDecision -Event 'waiting' -Payload (ConvertFrom-WsJson '{"notification_type":"auth_success"}') -LastToast $null -Now $now
        Assert-False $d.toast 'auth_success'
    }
    It 'does not repeat a toast for idle_prompt right after a finished turn' {
        $last = [ordered]@{ time = (ConvertTo-WsIsoTime $now.AddSeconds(-70)); kind = 'done' }
        $d = Get-WsEventDecision -Event 'waiting' -Payload (ConvertFrom-WsJson '{"notification_type":"idle_prompt"}') -LastToast $last -Now $now
        Assert-False $d.toast 'idle after done'
        $old = [ordered]@{ time = (ConvertTo-WsIsoTime $now.AddMinutes(-30)); kind = 'done' }
        $d = Get-WsEventDecision -Event 'waiting' -Payload (ConvertFrom-WsJson '{"notification_type":"idle_prompt"}') -LastToast $old -Now $now
        Assert-True $d.toast 'idle much later'
    }
    It 'reads the Codex payload from the last argument' {
        $p = Read-WsHookPayload @('{"type":"agent-turn-complete","last-assistant-message":"Done: fixed the parser."}')
        $d = Get-WsEventDecision -Event '' -Payload $p -LastToast $null -Now $now
        Assert-Equal 'done' $d.kind
        $t = Get-WsEventText -Kind 'done' -Task 'api' -Agent 'codex' -Payload $p
        Assert-Equal 'api - codex finished its turn' $t.title
        Assert-Equal 'Done: fixed the parser.' $t.body
    }
    It 'writes titles for each kind' {
        Assert-Equal 'ui - claude is waiting for you' (Get-WsEventText -Kind 'waiting' -Task 'ui' -Agent 'claude').title
        Assert-Equal 'ui - aider exited (code 3)' (Get-WsEventText -Kind 'exit' -Task 'ui' -Agent 'aider' -ExitCode 3).title
        $long = 'x' * 400
        Assert-True ((Get-WsEventText -Kind 'done' -Task 'ui' -Agent 'a' -Message $long).body.Length -le 160) 'body is shortened'
    }
    It 'escapes toast XML' {
        $x = Get-WsToastXml 'a <b> & "c"' "it's" 'squad'
        Assert-Match '<text>a &lt;b&gt; &amp; &quot;c&quot;</text>' $x
        Assert-Match '<text>it&apos;s</text>' $x
        Assert-Match 'placement="attribution">squad<' $x
        $doc = New-Object System.Xml.XmlDocument
        $doc.LoadXml($x)
        Assert-Equal 3 $doc.SelectNodes('//text').Count
    }
}

Describe 'Pane invocation' {
    $spec = [ordered]@{ command = @('claude', '--fast'); args = @('-c', 'x=1'); promptArgs = @('{prompt}'); promptFile = 'C:\w\api\.winsquad\prompt.md' }
    It 'appends the prompt after the agent arguments' {
        $inv = Get-WsPaneInvocation -Spec $spec -PromptText "Fix it`n" -ResolvedPath 'C:\bin\claude.exe'
        Assert-Equal 'claude' $inv.exe
        Assert-Equal @('--fast', '-c', 'x=1', 'Fix it') $inv.args
        Assert-Equal 'arg' $inv.promptMode
    }
    It 'points .cmd agents at the prompt file when cmd.exe would mangle the text' {
        $inv = Get-WsPaneInvocation -Spec $spec -PromptText 'Fix "this" & that' -ResolvedPath 'C:\npm\claude.cmd'
        Assert-Equal 'file' $inv.promptMode
        Assert-Match 'prompt\.md' $inv.args[-1]
        $ok = Get-WsPaneInvocation -Spec $spec -PromptText 'Fix this, then that' -ResolvedPath 'C:\npm\claude.cmd'
        Assert-Equal 'Fix this, then that' $ok.args[-1]
    }
    It 'substitutes {promptFile}' {
        $s = [ordered]@{ command = @('aider'); args = @(); promptArgs = @('--message-file', '{promptFile}'); promptFile = 'C:\w\p.md' }
        Assert-Equal @('--message-file', 'C:\w\p.md') (Get-WsPaneInvocation -Spec $s -PromptText 'x' -ResolvedPath 'C:\a\aider.exe').args
    }
    It 'skips prompt arguments when there is no prompt' {
        Assert-Equal @('--fast', '-c', 'x=1') (Get-WsPaneInvocation -Spec $spec -PromptText $null -ResolvedPath 'C:\bin\claude.exe').args
    }
    It 'notes agents that take no prompt' {
        $s = [ordered]@{ command = @('opencode'); args = @(); promptArgs = @(); promptFile = 'p.md' }
        $inv = Get-WsPaneInvocation -Spec $s -PromptText 'x' -ResolvedPath 'C:\bin\opencode.exe'
        Assert-Equal 0 $inv.args.Count
        Assert-Match 'no starting prompt' $inv.note
    }
}

Describe 'Status words' {
    $now = [datetime]::UtcNow
    $pane = [ordered]@{ pid = 1 }
    It 'derives task states' {
        Assert-Equal 'missing' (Get-WsTaskState -WorktreeExists $false -PaneRecord $null -Alive $false -LastEvent $null -LastChange $null)
        Assert-Equal 'not started' (Get-WsTaskState -WorktreeExists $true -PaneRecord $null -Alive $false -LastEvent $null -LastChange $null)
        Assert-Equal 'stopped' (Get-WsTaskState -WorktreeExists $true -PaneRecord $pane -Alive $false -LastEvent $null -LastChange $null)
        Assert-Equal 'working' (Get-WsTaskState -WorktreeExists $true -PaneRecord $pane -Alive $true -LastEvent $null -LastChange $null)
        $ev = [ordered]@{ kind = 'waiting'; time = (ConvertTo-WsIsoTime $now.AddMinutes(-1)) }
        Assert-Equal 'needs you' (Get-WsTaskState -WorktreeExists $true -PaneRecord $pane -Alive $true -LastEvent $ev -LastChange $null)
        Assert-Equal 'working' (Get-WsTaskState -WorktreeExists $true -PaneRecord $pane -Alive $true -LastEvent $ev -LastChange $now) 'files changed after the event'
        $ev.kind = 'done'
        Assert-Equal 'your turn' (Get-WsTaskState -WorktreeExists $true -PaneRecord $pane -Alive $true -LastEvent $ev -LastChange $null)
        $ev.kind = 'exit'
        Assert-Equal 'exited' (Get-WsTaskState -WorktreeExists $true -PaneRecord $pane -Alive $true -LastEvent $ev -LastChange $null)
    }
    It 'formats ages' {
        Assert-Equal '5s' (Format-WsAge ([TimeSpan]::FromSeconds(5.9)))
        Assert-Equal '3m' (Format-WsAge ([TimeSpan]::FromMinutes(3.5)))
        Assert-Equal '5h' (Format-WsAge ([TimeSpan]::FromHours(5)))
        Assert-Equal '3d' (Format-WsAge ([TimeSpan]::FromDays(3)))
    }
}

Describe 'CLI arguments' {
    It 'parses flags, options and positionals' {
        $p = ConvertFrom-WsArguments @('up', '--dry-run', '--only', 'a,b', '--layout=tabs', '-c', 'x.json')
        Assert-Equal 'up' $p.command
        Assert-True $p.options['dry-run'] 'flag'
        Assert-Equal 'a,b' $p.options['only']
        Assert-Equal 'tabs' $p.options['layout']
        Assert-Equal 'x.json' $p.options['config']
        Assert-Equal 0 $p.errors.Count
    }
    It 'rejects unknown options except for notify' {
        Assert-Match "unknown option '--nope'" (ConvertFrom-WsArguments @('status', '--nope')).errors[0]
        $n = ConvertFrom-WsArguments @('notify', '--agent', 'codex', '--weird', '{"type":"agent-turn-complete"}')
        Assert-Equal 0 $n.errors.Count
        Assert-Equal '{"type":"agent-turn-complete"}' $n.positionals[0]
    }
    It 'reports missing option values and unknown commands' {
        Assert-Match 'needs a value' (ConvertFrom-WsArguments @('up', '--only')).errors[0]
        Assert-Match 'unknown command' (ConvertFrom-WsArguments @('launch')).errors[0]
        Assert-Equal 'help' (ConvertFrom-WsArguments @()).command
    }
}
