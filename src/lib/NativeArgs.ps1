# Command-line quoting for Windows programs.
#
# Background (tested on Windows PowerShell 5.1.19041):
# * Windows programs split their command line with the MSVCRT rules:
#   backslashes are literal unless they precede a double quote, \" is a
#   literal quote, and "..." groups words.
# * Windows PowerShell 5.1 (and 7.x before 7.3, or with
#   $PSNativeCommandArgumentPassing = 'Legacy') builds that command line
#   badly: it wraps an argument in quotes only when it finds whitespace
#   outside an even number of quote characters, and it never escapes
#   embedded quotes. So `say "hi"` arrives as `say hi`.
# This file holds the escaping that makes `& $exe @args` safe anyway.

function ConvertTo-WsQuotedArgument([string]$Value) {
    # Standard MSVCRT quoting (what Python's list2cmdline and Rust do).
    if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append([char]34)
    $bs = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq [char]92) { $bs++; continue }
        if ($ch -eq [char]34) {
            [void]$sb.Append([char]92, 2 * $bs + 1)
            [void]$sb.Append([char]34)
            $bs = 0
            continue
        }
        if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
        [void]$sb.Append($ch)
    }
    if ($bs -gt 0) { [void]$sb.Append([char]92, 2 * $bs) }
    [void]$sb.Append([char]34)
    return $sb.ToString()
}

function Join-WsCommandLine([string[]]$Arguments) {
    # Build one command-line string (for ProcessStartInfo.Arguments or
    # Start-Process -ArgumentList). A lone ";" stays bare for wt.exe.
    $parts = foreach ($a in $Arguments) {
        if ($a -eq ';') { ';' } else { ConvertTo-WsQuotedArgument $a }
    }
    return ($parts -join ' ')
}

function Test-WsLegacyNeedQuotes([string]$Value) {
    # Mirrors NeedQuotes() in Windows PowerShell 5.1: every " counts,
    # escaped or not, and whitespace at an even count forces quoting.
    $quotes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq [char]34) { $quotes++ }
        elseif ([char]::IsWhiteSpace($ch) -and ($quotes % 2) -eq 0) { return $true }
    }
    return $false
}

function ConvertTo-WsLegacyArgument([string]$Value) {
    # Returns the string to hand to Windows PowerShell 5.1's native call so
    # that the program receives exactly $Value.
    if ($Value.Length -eq 0) { return '""' }
    $hasQuote = $Value.IndexOf([char]34) -ge 0
    $hasSpace = $Value -match '\s'
    if (-not $hasQuote -and -not ($Value.IndexOf([char]92) -ge 0 -and $hasSpace)) {
        # Nothing PowerShell can get wrong.
        return $Value
    }
    # 1) Backslash-escape quotes: \" and doubled backslashes before them.
    $sb = New-Object System.Text.StringBuilder
    $bs = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq [char]92) { $bs++; continue }
        if ($ch -eq [char]34) {
            [void]$sb.Append([char]92, 2 * $bs + 1)
            [void]$sb.Append([char]34)
            $bs = 0
            continue
        }
        if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
        [void]$sb.Append($ch)
    }
    $escaped = $sb.ToString()
    $trailing = $bs
    if (-not $hasSpace) {
        # PowerShell passes it unquoted; trailing backslashes stay literal.
        return $escaped + ('\' * $trailing)
    }
    if (Test-WsLegacyNeedQuotes $escaped) {
        # PowerShell will add the outer quotes; double trailing backslashes
        # so they do not escape the closing quote.
        return $escaped + ('\' * (2 * $trailing))
    }
    # 2) Every space sits inside quote pairs, so PowerShell will NOT add
    # outer quotes (e.g. `"all quoted"` or JSON). Quote it ourselves and
    # write literal quotes as "" (MSVCRT 2008+ rule, used by the C runtime,
    # Node, Python, Rust and Zig). Each literal quote adds two " chars, so
    # PowerShell's count stays odd at every space and it adds nothing.
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append([char]34)
    $bs = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq [char]92) { $bs++; continue }
        if ($ch -eq [char]34) {
            [void]$sb.Append([char]92, 2 * $bs)
            [void]$sb.Append('""')
            $bs = 0
            continue
        }
        if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
        [void]$sb.Append($ch)
    }
    [void]$sb.Append([char]92, 2 * $bs)
    [void]$sb.Append([char]34)
    return $sb.ToString()
}

function Test-WsLegacyArgumentPassing([string]$CommandPath) {
    # True when the current PowerShell mangles native arguments (see top).
    if (-not $script:WsIsWindows) { return $false }
    if ($PSVersionTable.PSVersion.Major -lt 7) { return $true }
    $mode = $null
    $var = Get-Variable -Name PSNativeCommandArgumentPassing -Scope Global -ErrorAction SilentlyContinue
    if ($var) { $mode = [string]$var.Value }
    if (-not $mode) { return $true }
    if ($mode -eq 'Legacy') { return $true }
    if ($mode -eq 'Windows' -and $CommandPath) {
        $ext = [IO.Path]::GetExtension($CommandPath).ToLowerInvariant()
        if (@('.bat', '.cmd', '.vbs', '.js', '.wsf') -contains $ext) { return $true }
    }
    return $false
}

function ConvertTo-WsNativeArguments([string[]]$Arguments, [string]$CommandPath) {
    # Arguments ready for `& $CommandPath @result` in this PowerShell.
    $legacy = Test-WsLegacyArgumentPassing $CommandPath
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($a in $Arguments) {
        if ($legacy) { $out.Add((ConvertTo-WsLegacyArgument $a)) }
        elseif ($a.Length -eq 0) { $out.Add('""') }
        else { $out.Add($a) }
    }
    return , $out.ToArray()
}

function Test-WsCmdSafeArgument([string]$Value) {
    # cmd.exe re-parses arguments of .cmd/.bat files: quotes, percent signs,
    # carets, &, |, <, > and line breaks can break out of the argument.
    return -not ($Value -match '["%!^&|<>()\r\n]')
}

function Split-WsCommandString([string]$Text) {
    # "claude --model opus" -> claude, --model, opus. Double or single quotes
    # group words; backslashes are literal (Windows paths).
    $result = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($Text)) { return , $result.ToArray() }
    $sb = New-Object System.Text.StringBuilder
    $quote = [char]0
    $have = $false
    foreach ($ch in $Text.ToCharArray()) {
        if ($quote -ne [char]0) {
            if ($ch -eq $quote) { $quote = [char]0 } else { [void]$sb.Append($ch) }
            continue
        }
        if ($ch -eq [char]34 -or $ch -eq [char]39) { $quote = $ch; $have = $true; continue }
        if ([char]::IsWhiteSpace($ch)) {
            if ($have -or $sb.Length -gt 0) { $result.Add($sb.ToString()); [void]$sb.Clear(); $have = $false }
            continue
        }
        [void]$sb.Append($ch)
    }
    if ($quote -ne [char]0) { throw "unclosed quote in command: $Text" }
    if ($have -or $sb.Length -gt 0) { $result.Add($sb.ToString()) }
    return , $result.ToArray()
}

function ConvertTo-WsShellQuoted([string]$Value) {
    # POSIX sh single-quoting (for tmux and the Unix hook commands).
    if ($Value -match '^[A-Za-z0-9_./:=@%+-]+$') { return $Value }
    return "'" + ($Value -replace "'", "'\''") + "'"
}

function ConvertTo-WsTomlString([string]$Value) {
    # TOML literal string when possible, basic string otherwise.
    if ($Value.IndexOf([char]39) -lt 0 -and $Value -notmatch '[\r\n]') { return "'" + $Value + "'" }
    $s = $Value -replace '\\', '\\' -replace '"', '\"' -replace "`r", '\r' -replace "`n", '\n'
    return '"' + $s + '"'
}
