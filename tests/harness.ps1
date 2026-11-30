# A tiny test harness, so the tests need nothing installed: Windows ships
# Pester 3.4, CI images ship Pester 5, and the two use different syntax.
# Runs on Windows PowerShell 5.1 and PowerShell 7 (Windows, Linux, macOS).

$script:TestResults = New-Object System.Collections.Generic.List[object]
$script:TestGroup = ''
$script:TestIsWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
$script:TestIsDesktop = $PSVersionTable.PSEdition -eq 'Desktop'

function Describe([string]$Name, [scriptblock]$Body) {
    $script:TestGroup = $Name
    try { & $Body } finally { $script:TestGroup = '' }
}

function It([string]$Name, [scriptblock]$Body, [string]$Skip) {
    $full = if ($script:TestGroup) { "$($script:TestGroup) > $Name" } else { $Name }
    if ($Skip) {
        $script:TestResults.Add([pscustomobject]@{ Name = $full; Status = 'skip'; Message = $Skip })
        Write-Host ("ok - {0} # SKIP {1}" -f $full, $Skip) -ForegroundColor DarkGray
        return
    }
    try {
        & $Body
        $script:TestResults.Add([pscustomobject]@{ Name = $full; Status = 'pass'; Message = '' })
        Write-Host ("ok - {0}" -f $full) -ForegroundColor Green
    } catch {
        $msg = $_.Exception.Message
        $where = ''
        if ($_.InvocationInfo) { $where = ' (line {0})' -f $_.InvocationInfo.ScriptLineNumber }
        $script:TestResults.Add([pscustomobject]@{ Name = $full; Status = 'fail'; Message = $msg + $where })
        Write-Host ("not ok - {0}`n    {1}{2}" -f $full, $msg, $where) -ForegroundColor Red
    }
}

function Format-TestValue($Value) {
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [string]) { return "'" + $Value + "'" }
    if (($Value -is [System.Collections.IEnumerable]) -or ($Value -is [System.Management.Automation.PSCustomObject])) { return (ConvertTo-WsJson $Value -Compress) }
    return [string]$Value
}

function Assert-Equal($Expected, $Actual, [string]$Message) {
    $e = $Expected; $a = $Actual
    $complex = { param($v) ($null -ne $v) -and (-not ($v -is [string])) -and (($v -is [System.Collections.IEnumerable]) -or ($v -is [System.Management.Automation.PSCustomObject])) }
    if ((& $complex $e) -or (& $complex $a)) {
        $ej = ConvertTo-WsJson $e -Compress
        $aj = ConvertTo-WsJson $a -Compress
        if ($ej -cne $aj) { throw ("{0}expected {1}`n    but got  {2}" -f $(if ($Message) { "$Message`: " } else { '' }), $ej, $aj) }
        return
    }
    if ($null -eq $e -and $null -eq $a) { return }
    if ($null -eq $e -or $null -eq $a -or -not ($e -ceq $a)) {
        throw ("{0}expected {1} but got {2}" -f $(if ($Message) { "$Message`: " } else { '' }), (Format-TestValue $e), (Format-TestValue $a))
    }
}

function Assert-True($Value, [string]$Message) {
    if (-not $Value) { throw ("expected true: {0}" -f $Message) }
}

function Assert-False($Value, [string]$Message) {
    if ($Value) { throw ("expected false: {0}" -f $Message) }
}

function Assert-Match([string]$Pattern, [string]$Actual, [string]$Message) {
    if ($Actual -notmatch $Pattern) { throw ("{0}'{1}' does not match /{2}/" -f $(if ($Message) { "$Message`: " } else { '' }), $Actual, $Pattern) }
}

function Assert-Contains($Collection, $Item, [string]$Message) {
    if (@($Collection) -notcontains $Item) { throw ("{0}{1} not found in {2}" -f $(if ($Message) { "$Message`: " } else { '' }), (Format-TestValue $Item), (Format-TestValue @($Collection))) }
}

function Assert-Throws([scriptblock]$Body, [string]$Pattern) {
    $threw = $false
    try { & $Body } catch {
        $threw = $true
        if ($Pattern -and $_.Exception.Message -notmatch $Pattern) { throw ("threw '{0}', expected /{1}/" -f $_.Exception.Message, $Pattern) }
    }
    if (-not $threw) { throw ("expected an error matching /{0}/" -f $Pattern) }
}

function New-TestDir([string]$Prefix = 'ws') {
    $base = [IO.Path]::GetTempPath()
    $dir = Join-Path $base ("{0}-{1}" -f $Prefix, [Guid]::NewGuid().ToString('N').Substring(0, 10))
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    # Resolve 8.3 short names (C:\Users\LONGNA~1) so paths compare cleanly.
    return (Get-Item -LiteralPath $dir).FullName
}

function Invoke-TestGit([string]$Repo, [string[]]$Arguments) {
    $r = Invoke-WsProcess -FilePath 'git' -ArgumentList (@('-C', $Repo, '-c', 'user.name=winsquad test', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false') + $Arguments)
    if ($r.ExitCode -ne 0) { throw ("git {0}: {1}" -f ($Arguments -join ' '), $r.Stderr) }
    return $r.Stdout
}

function New-TestRepo([string]$Name = 'app') {
    $parent = New-TestDir 'wsrepo'
    $repo = Join-Path $parent $Name
    New-Item -ItemType Directory -Force -Path $repo | Out-Null
    Invoke-TestGit $repo @('init', '-q') | Out-Null
    Invoke-TestGit $repo @('checkout', '-q', '-b', 'main') | Out-Null
    Invoke-TestGit $repo @('config', 'user.name', 'winsquad test') | Out-Null
    Invoke-TestGit $repo @('config', 'user.email', 'test@example.invalid') | Out-Null
    Invoke-TestGit $repo @('config', 'core.autocrlf', 'false') | Out-Null
    [IO.File]::WriteAllText((Join-Path $repo 'README.md'), "# app`n")
    Invoke-TestGit $repo @('add', '-A') | Out-Null
    Invoke-TestGit $repo @('commit', '-q', '-m', 'init') | Out-Null
    return $repo
}

function Remove-TestDir([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-TestCli {
    # Runs the real entry script in a child PowerShell so exit codes and
    # output are exactly what a user sees.
    param([string]$Cwd, [string[]]$Arguments, [hashtable]$Environment)
    $exe = if ($script:TestIsDesktop) { 'powershell.exe' } elseif ($script:TestIsWindows) { 'pwsh.exe' } else { 'pwsh' }
    $entry = Join-Path (Join-Path $script:TestRoot 'src') 'winsquad.ps1'
    $pre = @('-NoLogo', '-NoProfile')
    if ($script:TestIsWindows) { $pre += @('-ExecutionPolicy', 'Bypass') }
    $envs = @{ NO_COLOR = '1'; WINSQUAD_NO_TOAST = '1' }
    if ($Environment) { foreach ($k in $Environment.Keys) { $envs[$k] = $Environment[$k] } }
    $r = Invoke-WsProcess -FilePath $exe -ArgumentList ($pre + @('-File', $entry) + $Arguments) -WorkingDirectory $Cwd -Environment $envs
    return $r
}

function Write-TestSummary {
    $pass = @($script:TestResults | Where-Object { $_.Status -eq 'pass' }).Count
    $fail = @($script:TestResults | Where-Object { $_.Status -eq 'fail' }).Count
    $skip = @($script:TestResults | Where-Object { $_.Status -eq 'skip' }).Count
    Write-Host ''
    Write-Host ("{0} passed, {1} failed, {2} skipped ({3} {4})" -f $pass, $fail, $skip, $PSVersionTable.PSEdition, $PSVersionTable.PSVersion)
    foreach ($f in @($script:TestResults | Where-Object { $_.Status -eq 'fail' })) { Write-Host ("FAILED: {0}`n    {1}" -f $f.Name, $f.Message) -ForegroundColor Red }
    return $fail
}
