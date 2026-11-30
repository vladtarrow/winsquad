# Windows-only checks: what wt.exe really receives, and .cmd agents.

$script:WinOnly = if ($script:TestIsWindows) { '' } else { 'Windows only' }
$script:DesktopOnly = if ($script:TestIsWindows -and $script:TestIsDesktop) { '' } else { 'needs Windows PowerShell 5.1 (Add-Type -OutputType ConsoleApplication)' }

Describe 'Windows Terminal command line (fake wt.exe)' {
    It 'hands wt.exe the exact argv, even with spaces in paths' -Skip $script:DesktopOnly {
        $work = New-TestDir 'wswt'
        $exe = Join-Path $work 'fake-wt.exe'
        $code = @'
using System;
using System.IO;
using System.Text;
public static class FakeWt {
    public static int Main(string[] args) {
        var sb = new StringBuilder("[");
        for (int i = 0; i < args.Length; i++) {
            if (i > 0) sb.Append(",");
            sb.Append('"');
            foreach (char ch in args[i]) {
                if (ch == '"' || ch == '\\') { sb.Append('\\'); sb.Append(ch); }
                else if (ch < 32 || ch > 126) { sb.Append("\\u" + ((int)ch).ToString("x4")); }
                else { sb.Append(ch); }
            }
            sb.Append('"');
        }
        sb.Append("]");
        File.WriteAllText(Environment.GetEnvironmentVariable("WS_FAKE_WT_OUT"), sb.ToString());
        return 0;
    }
}
'@
        Add-Type -TypeDefinition $code -Language CSharp -OutputAssembly $exe -OutputType ConsoleApplication
        $repo = New-TestRepo 'my repo'
        $parent = Split-Path -Parent $repo
        try {
            $cfg = [ordered]@{ name = 'wtcheck'; tasks = @(
                    [ordered]@{ name = 'one'; agent = 'shell' },
                    [ordered]@{ name = 'two'; agent = 'shell' },
                    [ordered]@{ name = 'three'; agent = 'shell' }) }
            Write-WsJsonFile (Join-Path $repo 'winsquad.json') $cfg
            $out = Join-Path $work 'argv.json'
            $r = Invoke-TestCli -Cwd $repo -Arguments @('up', '--terminal', 'wt') -Environment @{ WINSQUAD_WT = $exe; WS_FAKE_WT_OUT = $out }
            Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
            $deadline = (Get-Date).AddSeconds(20)
            while (-not (Test-Path -LiteralPath $out) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
            Assert-True (Test-Path -LiteralPath $out) 'fake wt.exe ran'
            $argv = ConvertFrom-WsJson (Read-WsTextFile $out)
            Assert-Equal '-w' $argv[0]
            Assert-Equal 'winsquad-wtcheck' $argv[1]
            Assert-Equal 'new-tab' $argv[2]
            Assert-Equal 4 @($argv | Where-Object { $_ -eq ';' }).Count 'separators for a 3-pane grid'
            $dirs = New-Object System.Collections.Generic.List[string]
            for ($i = 0; $i -lt $argv.Count - 1; $i++) { if ($argv[$i] -eq '-d') { $dirs.Add($argv[$i + 1]) } }
            Assert-Equal 3 $dirs.Count
            foreach ($d in $dirs) {
                Assert-True (Test-Path -LiteralPath $d) "worktree exists: $d"
                Assert-Match 'my repo\.winsquad' $d
            }
            $i = [Array]::IndexOf([object[]]$argv, 'powershell.exe')
            Assert-True ($i -gt 0) 'pane command present'
            Assert-Equal @('powershell.exe', '-NoLogo', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File') @($argv[$i..($i + 5)])
            Assert-True (Test-Path -LiteralPath $argv[$i + 6]) 'pane.ps1 path survived intact'
            Assert-Equal '-SquadDir' $argv[$i + 7]
            Assert-True (Test-Path -LiteralPath $argv[$i + 8]) 'squad dir path survived intact'
        } finally {
            Invoke-TestCli -Cwd $repo -Arguments @('clean', '--force', '--branches') | Out-Null
            Remove-TestDir $parent
            Remove-TestDir $work
        }
    }
}

Describe '.cmd agents' {
    $py = $null
    foreach ($c in @('python')) {
        $cmd = Get-Command $c -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notmatch 'WindowsApps' } | Select-Object -First 1
        if ($cmd) { $py = $cmd.Source }
    }
    $skip = $script:WinOnly
    if (-not $skip -and -not $py) { $skip = 'python not found' }
    It 'gets a pointer to the prompt file when cmd.exe would mangle the prompt' -Skip $skip {
        $repo = New-TestRepo 'cmdrepo'
        $parent = Split-Path -Parent $repo
        try {
            $fake = Join-Path $parent 'fake agent.cmd'
            $record = Join-Path (Join-Path $PSScriptRoot 'fixtures') 'record-args.py'
            [IO.File]::WriteAllText($fake, ("@`"{0}`" `"{1}`" %*`r`n" -f $py, $record))
            $cfg = [ordered]@{ name = 'cmds'; tasks = @(
                    [ordered]@{ name = 'risky'; agent = 'claude'; command = @($fake); prompt = 'Fix "x" & delete 100% of y' },
                    [ordered]@{ name = 'safe'; agent = 'claude'; command = @($fake); prompt = 'Fix the parser, then add tests.' }) }
            Write-WsJsonFile (Join-Path $repo 'winsquad.json') $cfg
            $r = Invoke-TestCli -Cwd $repo -Arguments @('up', '--no-hooks') -Environment @{ WINSQUAD_NO_LAUNCH = '1' }
            Assert-Equal 0 $r.ExitCode ($r.Stdout + $r.Stderr)
            $squadDir = Join-Path (Join-Path (Join-Path $repo '.git') 'winsquad') 'cmds'
            $pane = Join-Path (Join-Path $script:TestRoot 'src') 'pane.ps1'
            foreach ($task in @('risky', 'safe')) {
                $out = Join-Path $parent "$task.json"
                $p = Invoke-WsProcess -FilePath 'powershell.exe' -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $pane, '-SquadDir', $squadDir, '-Task', $task) -Environment @{ WS_FAKE_OUT = $out; WINSQUAD_NO_TOAST = '1'; NO_COLOR = '1' }
                Assert-True (Test-Path -LiteralPath $out) ("agent ran for ${task}: " + $p.Stdout + $p.Stderr)
                $data = ConvertFrom-WsJson (Read-WsTextFile $out)
                if ($task -eq 'risky') {
                    Assert-Match '^Your task is in the file \.winsquad/prompt\.md' (@($data.args) -join ' ')
                    Assert-Match 'prompt is passed as a pointer' $p.Stdout
                } else {
                    Assert-Equal 'Fix the parser, then add tests.' (@($data.args) -join ' ')
                }
            }
        } finally {
            Invoke-TestCli -Cwd $repo -Arguments @('clean', '--force', '--branches') | Out-Null
            Remove-TestDir $parent
        }
    }
}
