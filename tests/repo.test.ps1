# Repository hygiene: encodings, line endings, schema, READMEs.

Describe 'Repository' {
    $root = $script:TestRoot
    It 'keeps every PowerShell file pure ASCII (5.1 reads BOM-less files as ANSI)' {
        $bad = New-Object System.Collections.Generic.List[string]
        foreach ($dir in @('src', 'tests', 'examples')) {
            $files = Get-ChildItem -LiteralPath (Join-Path $root $dir) -Recurse -File | Where-Object { @('.ps1', '.psm1', '.psd1') -contains $_.Extension }
            foreach ($f in $files) {
                $bytes = [IO.File]::ReadAllBytes($f.FullName)
                foreach ($b in $bytes) { if ($b -gt 127) { $bad.Add($f.FullName); break } }
            }
        }
        Assert-Equal 0 $bad.Count ('non-ASCII: ' + ($bad -join ', '))
    }
    It 'keeps CRLF line endings in .cmd files' {
        $t = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'bin') 'winsquad.cmd'))
        Assert-False ($t -match '(?<!\r)\n') 'every LF has a CR before it'
    }
    It 'documents every config key in the JSON schema' {
        $schema = Read-WsJsonFile (Join-Path (Join-Path $root 'schema') 'winsquad.schema.json')
        $top = @($schema.properties.Keys)
        foreach ($k in $script:WsConfigKeys) { Assert-Contains $top $k 'top-level key in schema' }
        foreach ($k in $top) { Assert-Contains $script:WsConfigKeys $k 'schema key known to the parser' }
        $taskProps = @($schema.properties.tasks.items.properties.Keys)
        foreach ($k in $script:WsTaskKeys) { Assert-Contains $taskProps $k 'task key in schema' }
        $agentProps = @($schema.properties.agents.additionalProperties.properties.Keys)
        foreach ($k in $script:WsAgentKeys) { Assert-Contains $agentProps $k 'agent key in schema' }
        foreach ($p in @($script:WsAgentPresets.Keys)) { Assert-Contains $schema.properties.agents.additionalProperties.properties.extends.enum $p 'preset in schema' }
    }
    It 'ships an example config that parses' {
        $ex = Join-Path (Join-Path $root 'examples') 'winsquad.json'
        $c = Get-WsSquadConfig -Path $ex -RepoRoot (Join-Path $root 'examples')
        Assert-True ($c.tasks.Count -ge 2) 'example has tasks'
    }
    It 'has the MIT license with the right holder' {
        Assert-Match 'Copyright \(c\) 2026 Vladyslav Tarasenko' (Read-WsTextFile (Join-Path $root 'LICENSE'))
    }

    $langs = [ordered]@{ 'README.md' = 'English'; 'README.zh-CN.md' = ([string][char]0x7B80 + [char]0x4F53 + [char]0x4E2D + [char]0x6587); 'README.es.md' = ('Espa' + [char]0x00F1 + 'ol'); 'README.de.md' = 'Deutsch'; 'README.fr.md' = ('Fran' + [char]0x00E7 + 'ais'); 'README.it.md' = 'Italiano'; 'README.pt-BR.md' = ('Portugu' + [char]0x00EA + 's') }
    $getBlocks = {
        param([string]$Text)
        $blocks = New-Object System.Collections.Generic.List[string]
        foreach ($m in [regex]::Matches($Text, '(?ms)^```[^\n]*\n.*?^```')) { $blocks.Add($m.Value) }
        return , $blocks.ToArray()
    }
    It 'has all seven READMEs with the language switcher on line 1' {
        foreach ($file in $langs.Keys) {
            $path = Join-Path $root $file
            Assert-True (Test-Path -LiteralPath $path) "$file exists"
            $first = ((Read-WsTextFile $path) -split "`n")[0].Trim()
            Assert-True ($first.Contains('**' + $langs[$file] + '**')) "$file bolds its own language: $first"
            foreach ($other in $langs.Keys) {
                if ($other -ne $file) { Assert-True ($first.Contains('](' + $other + ')')) "$file links $other" }
            }
        }
    }
    It 'keeps code blocks byte-identical across translations' {
        $en = & $getBlocks (Read-WsTextFile (Join-Path $root 'README.md'))
        Assert-True ($en.Count -ge 3) 'English README has code blocks'
        foreach ($file in @($langs.Keys | Where-Object { $_ -ne 'README.md' })) {
            $path = Join-Path $root $file
            if (-not (Test-Path -LiteralPath $path)) { throw "$file missing" }
            $tr = & $getBlocks (Read-WsTextFile $path)
            Assert-Equal $en.Count $tr.Count "$file code block count"
            for ($i = 0; $i -lt $en.Count; $i++) { Assert-Equal $en[$i] $tr[$i] "$file code block $($i + 1)" }
        }
    }
    It 'has working relative links in every README' {
        foreach ($file in $langs.Keys) {
            $path = Join-Path $root $file
            if (-not (Test-Path -LiteralPath $path)) { throw "$file missing" }
            $text = Read-WsTextFile $path
            foreach ($m in [regex]::Matches($text, '\]\(([^)#\s]+)(#[^)]*)?\)')) {
                $target = $m.Groups[1].Value
                if ($target -match '^(https?|mailto):') { continue }
                Assert-True (Test-Path -LiteralPath (Join-Path $root $target)) "$file links to missing $target"
            }
        }
    }
}
