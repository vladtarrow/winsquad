# A stand-in "agent" for trying winsquad without any agent CLI installed
# (use "agent": "demo"). It prints its prompt, then "works" for a while,
# appending lines to DEMO-<task>.md in its worktree. With -Ask it then asks
# a question the way a real agent asks for permission, which fires the
# "waiting for you" toast. Without -Ask it finishes its turn, which fires
# the "finished its turn" toast.
#   "args": ["--work=20", "--ask"]
# (No param() block: like npm's .ps1 shims, it reads plain $args.)
$WorkSeconds = 3
$Ask = $false
$PromptFile = $null
foreach ($a in $args) {
    if ($a -match '^--work=(\d+)$') { $WorkSeconds = [int]$Matches[1] }
    elseif ($a -eq '--ask') { $Ask = $true }
    else { $PromptFile = $a }
}

$task = $env:WINSQUAD_TASK
if (-not $task) { $task = 'demo' }
$entry = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'src') 'winsquad.ps1'
$psExe = 'pwsh'
if ($PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows) { $psExe = 'powershell.exe' }

function Send-DemoEvent([string]$EventName, [string]$Message) {
    # Same call a real agent hook makes: a separate PowerShell process.
    & $psExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $entry notify --agent demo --task $task --event $EventName --message $Message
}

Write-Host "demo agent for task '$task' (a stand-in, not a real coding agent)"
if ($PromptFile -and (Test-Path -LiteralPath $PromptFile)) {
    Write-Host 'prompt:'
    foreach ($line in [IO.File]::ReadAllLines($PromptFile)) { Write-Host ('  ' + $line) }
}
$note = Join-Path (Get-Location).ProviderPath ("DEMO-{0}.md" -f $task)
[IO.File]::WriteAllText($note, "# Demo notes for task $task`n`n")
for ($i = 1; $i -le $WorkSeconds; $i++) {
    Start-Sleep -Seconds 1
    if ($i % 2 -eq 0) { [IO.File]::AppendAllText($note, "- step $i`n") }
    Write-Host ("working... {0}/{1}s" -f $i, $WorkSeconds)
}
Write-Host "wrote $note"

if ($Ask) {
    Send-DemoEvent 'waiting' 'demo agent asks: may I run the tests?'
    $answer = Read-Host 'may I run the tests? (y/n)'
    Write-Host "you said: $answer"
}
Send-DemoEvent 'done' ("finished; wrote DEMO-{0}.md" -f $task)
Write-Host 'turn finished. Press Enter to exit the demo agent.'
[void](Read-Host)
