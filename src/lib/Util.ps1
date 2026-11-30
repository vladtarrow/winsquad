# Shared helpers. Works on Windows PowerShell 5.1 and PowerShell 7+.
# Keep every .ps1 in this repo pure ASCII: Windows PowerShell 5.1 reads
# BOM-less UTF-8 scripts in the ANSI code page.

$script:WsIsWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
$script:WsUtf8 = New-Object System.Text.UTF8Encoding $false
$script:WsInvariant = [Globalization.CultureInfo]::InvariantCulture
$script:WsLibDir = $PSScriptRoot

function Get-WsRoot {
    # The winsquad install folder (the one holding src\ and bin\).
    return (Split-Path -Parent (Split-Path -Parent $script:WsLibDir))
}

function Get-WsEntryScript {
    return (Join-Path (Join-Path (Get-WsRoot) 'src') 'winsquad.ps1')
}

function Get-WsVersion {
    return '0.1.0'
}

# ---------------------------------------------------------------- files

function Read-WsTextFile([string]$Path) {
    # UTF-8 with or without BOM (BOM is detected and dropped).
    return [IO.File]::ReadAllText($Path, $script:WsUtf8)
}

function Write-WsTextFile([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    # Write to a temp file first so readers never see half a file.
    $tmp = $Path + '.tmp' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    [IO.File]::WriteAllText($tmp, $Text, $script:WsUtf8)
    if (Test-Path -LiteralPath $Path) {
        [IO.File]::Copy($tmp, $Path, $true)
        [IO.File]::Delete($tmp)
    } else {
        [IO.File]::Move($tmp, $Path)
    }
}

function Add-WsTextLine([string]$Path, [string]$Line) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::AppendAllText($Path, $Line + "`n", $script:WsUtf8)
}

function Read-WsJsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = Read-WsTextFile $Path
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    return ConvertFrom-WsJson $text
}

function Write-WsJsonFile([string]$Path, $Object) {
    Write-WsTextFile $Path ((ConvertTo-WsJson $Object) + "`n")
}

# ---------------------------------------------------------------- JSON

function ConvertTo-WsHashtable($InputObject) {
    # ConvertFrom-Json gives PSCustomObjects; turn them into ordered
    # hashtables so both PowerShell editions behave the same.
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) {
            $h[$p.Name] = ConvertTo-WsHashtable $p.Value
        }
        return $h
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in @($InputObject.Keys)) { $h[[string]$k] = ConvertTo-WsHashtable $InputObject[$k] }
        return $h
    }
    if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
        $list = New-Object System.Collections.ArrayList
        foreach ($item in $InputObject) { [void]$list.Add((ConvertTo-WsHashtable $item)) }
        return , $list.ToArray()
    }
    return $InputObject
}

function ConvertFrom-WsJson([string]$Text) {
    $parsed = ConvertFrom-Json -InputObject $Text
    return ConvertTo-WsHashtable $parsed
}

function ConvertTo-WsJsonString([string]$Value) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $Value.ToCharArray()) {
        $code = [int]$ch
        switch ($code) {
            34 { [void]$sb.Append('\"'); continue }
            92 { [void]$sb.Append('\\'); continue }
            8 { [void]$sb.Append('\b'); continue }
            12 { [void]$sb.Append('\f'); continue }
            10 { [void]$sb.Append('\n'); continue }
            13 { [void]$sb.Append('\r'); continue }
            9 { [void]$sb.Append('\t'); continue }
            default {
                if ($code -lt 32) { [void]$sb.Append('\u' + $code.ToString('x4')) }
                else { [void]$sb.Append($ch) }
            }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function ConvertTo-WsJson($InputObject, [switch]$Compress) {
    # Deterministic JSON writer: same output on 5.1 and 7, 2-space indent.
    $sb = New-Object System.Text.StringBuilder
    Write-WsJsonValue $sb $InputObject 0 ([bool]$Compress)
    return $sb.ToString()
}

function Write-WsJsonValue([System.Text.StringBuilder]$sb, $v, [int]$depth, [bool]$compress) {
    if ($depth -gt 50) { throw 'JSON nesting too deep' }
    $nl = "`n"; $pad = ''; $padIn = ''; $sep = ': '
    if ($compress) { $nl = ''; $sep = ':' } else { $pad = '  ' * $depth; $padIn = '  ' * ($depth + 1) }
    if ($null -eq $v) { [void]$sb.Append('null'); return }
    if ($v -is [bool]) { if ($v) { [void]$sb.Append('true') } else { [void]$sb.Append('false') }; return }
    if ($v -is [string] -or $v -is [char]) { [void]$sb.Append((ConvertTo-WsJsonString ([string]$v))); return }
    if ($v -is [datetime]) { [void]$sb.Append((ConvertTo-WsJsonString ($v.ToUniversalTime().ToString('o')))); return }
    if ($v -is [int] -or $v -is [long] -or $v -is [System.Int16] -or $v -is [byte] -or $v -is [uint32] -or $v -is [uint64] -or $v -is [decimal]) {
        [void]$sb.Append(([IFormattable]$v).ToString($null, $script:WsInvariant)); return
    }
    if ($v -is [double] -or $v -is [single]) {
        [void]$sb.Append(([double]$v).ToString('R', $script:WsInvariant)); return
    }
    if ($v -is [System.Collections.IDictionary] -or $v -is [System.Management.Automation.PSCustomObject]) {
        $pairs = New-Object System.Collections.ArrayList
        if ($v -is [System.Collections.IDictionary]) {
            $keys = @($v.Keys)
            if (-not ($v -is [System.Collections.Specialized.OrderedDictionary])) { $keys = @($keys | Sort-Object) }
            foreach ($k in $keys) { [void]$pairs.Add(@([string]$k, $v[$k])) }
        } else {
            foreach ($p in $v.PSObject.Properties) { [void]$pairs.Add(@($p.Name, $p.Value)) }
        }
        if ($pairs.Count -eq 0) { [void]$sb.Append('{}'); return }
        [void]$sb.Append('{').Append($nl)
        for ($i = 0; $i -lt $pairs.Count; $i++) {
            [void]$sb.Append($padIn).Append((ConvertTo-WsJsonString $pairs[$i][0])).Append($sep)
            Write-WsJsonValue $sb $pairs[$i][1] ($depth + 1) $compress
            if ($i -lt $pairs.Count - 1) { [void]$sb.Append(',') }
            [void]$sb.Append($nl)
        }
        [void]$sb.Append($pad).Append('}')
        return
    }
    if ($v -is [System.Collections.IEnumerable]) {
        $items = @($v)
        if ($items.Count -eq 0) { [void]$sb.Append('[]'); return }
        [void]$sb.Append('[').Append($nl)
        for ($i = 0; $i -lt $items.Count; $i++) {
            [void]$sb.Append($padIn)
            Write-WsJsonValue $sb $items[$i] ($depth + 1) $compress
            if ($i -lt $items.Count - 1) { [void]$sb.Append(',') }
            [void]$sb.Append($nl)
        }
        [void]$sb.Append($pad).Append(']')
        return
    }
    [void]$sb.Append((ConvertTo-WsJsonString ([string]$v)))
}

function Remove-WsJsonComments([string]$Text) {
    # JSONC -> JSON: drops // and /* */ comments and trailing commas,
    # leaving string contents alone.
    $sb = New-Object System.Text.StringBuilder
    $i = 0
    $n = $Text.Length
    $inString = $false
    while ($i -lt $n) {
        $c = $Text[$i]
        if ($inString) {
            [void]$sb.Append($c)
            if ($c -eq [char]92 -and ($i + 1) -lt $n) {
                [void]$sb.Append($Text[$i + 1])
                $i += 2
                continue
            }
            if ($c -eq [char]34) { $inString = $false }
            $i++
            continue
        }
        if ($c -eq [char]34) { $inString = $true; [void]$sb.Append($c); $i++; continue }
        if ($c -eq [char]47 -and ($i + 1) -lt $n) {
            $d = $Text[$i + 1]
            if ($d -eq [char]47) {
                while ($i -lt $n -and $Text[$i] -ne [char]10) { $i++ }
                continue
            }
            if ($d -eq [char]42) {
                $end = $Text.IndexOf('*/', $i + 2)
                if ($end -lt 0) { throw 'unterminated /* comment' }
                $comment = $Text.Substring($i, $end + 2 - $i)
                # keep line breaks so JSON error line numbers stay right
                $breaks = ($comment.ToCharArray() | Where-Object { $_ -eq [char]10 }).Count
                [void]$sb.Append(' ').Append(("`n" * $breaks))
                $i = $end + 2
                continue
            }
        }
        if ($c -eq [char]125 -or $c -eq [char]93) {
            $j = $sb.Length - 1
            while ($j -ge 0 -and [char]::IsWhiteSpace($sb[$j])) { $j-- }
            if ($j -ge 0 -and $sb[$j] -eq [char]44) { [void]$sb.Remove($j, 1) }
        }
        [void]$sb.Append($c)
        $i++
    }
    if ($inString) { throw 'unterminated string' }
    return $sb.ToString()
}

# ---------------------------------------------------------------- misc

function Get-WsUtcNow {
    return [DateTime]::UtcNow
}

function ConvertTo-WsIsoTime([datetime]$Time) {
    return $Time.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $script:WsInvariant)
}

function ConvertFrom-WsIsoTime($Text) {
    if ($null -eq $Text) { return $null }
    if ($Text -is [datetime]) { return $Text.ToUniversalTime() }
    $styles = [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal
    $out = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Text, $script:WsInvariant, $styles, [ref]$out)) { return $out }
    return $null
}

function Format-WsAge([TimeSpan]$Span) {
    if ($Span.TotalSeconds -lt 0) { $Span = [TimeSpan]::Zero }
    if ($Span.TotalSeconds -lt 60) { return ('{0}s' -f [int][Math]::Floor($Span.TotalSeconds)) }
    if ($Span.TotalMinutes -lt 60) { return ('{0}m' -f [int][Math]::Floor($Span.TotalMinutes)) }
    if ($Span.TotalHours -lt 48) { return ('{0}h' -f [int][Math]::Floor($Span.TotalHours)) }
    return ('{0}d' -f [int][Math]::Floor($Span.TotalDays))
}

function Format-WsNumber([double]$Value) {
    # Culture-proof: wt.exe needs "0.5", never "0,5".
    $s = $Value.ToString('0.###', $script:WsInvariant)
    return $s
}

function Get-WsShortHash([string]$Text, [int]$Length = 16) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash($script:WsUtf8.GetBytes($Text))
    } finally { $sha.Dispose() }
    $hex = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    return $hex.Substring(0, $Length)
}

function Get-WsFullPath([string]$Path, [string]$BasePath) {
    if ([string]::IsNullOrEmpty($Path)) { return $Path }
    if (-not [IO.Path]::IsPathRooted($Path)) {
        if (-not $BasePath) { $BasePath = (Get-Location).ProviderPath }
        $Path = [IO.Path]::Combine($BasePath, $Path)
    }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.Length -gt 3) { $full = $full.TrimEnd([char]92, [char]47) }
    return $full
}

function Test-WsSamePath([string]$A, [string]$B) {
    if (-not $A -or -not $B) { return $false }
    $x = Get-WsFullPath $A
    $y = Get-WsFullPath $B
    if ($script:WsIsWindows) { return [string]::Equals($x, $y, [StringComparison]::OrdinalIgnoreCase) }
    return [string]::Equals($x, $y, [StringComparison]::Ordinal)
}

function ConvertTo-WsForwardSlash([string]$Path) {
    return ($Path -replace '\\', '/')
}

function Get-WsFirstLine([string]$Text, [int]$Max = 160) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    $line = ''
    foreach ($l in ($Text -split "`r?`n")) {
        if (-not [string]::IsNullOrWhiteSpace($l)) { $line = $l.Trim(); break }
    }
    if ($line.Length -gt $Max) { $line = $line.Substring(0, $Max - 3).TrimEnd() + '...' }
    return $line
}

function Test-WsColor {
    if ($env:NO_COLOR) { return $false }
    try { if ([Console]::IsOutputRedirected) { return $false } } catch { return $false }
    return $true
}

function Write-WsLine([string]$Text = '', [string]$Color) {
    if ($Color -and (Test-WsColor)) { Write-Host $Text -ForegroundColor $Color }
    else { Write-Host $Text }
}

function Write-WsWarn([string]$Text) {
    Write-WsLine ('warning: ' + $Text) 'Yellow'
}

function Get-WsHomeDir {
    if ($script:WsIsWindows) { return $env:USERPROFILE }
    return $env:HOME
}
