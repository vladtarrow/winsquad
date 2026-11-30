# Contributing to winsquad

Thanks for helping. winsquad is a small PowerShell module, so the bar for a change is simple: it must keep working on the Windows PowerShell 5.1 that ships with Windows 10 and 11, with nothing to install.

## Run the tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

```sh
pwsh -NoProfile -File tests/run.ps1
```

The tests use a tiny built-in harness (`tests/harness.ps1`), not Pester, because Windows ships Pester 3.4 and CI images ship Pester 5, which use different syntax. `-Filter unit` runs only `tests/unit.test.ps1`. Integration tests create throwaway git repositories in your temp folder and need `git` and `python` (Python stands in for a native agent CLI).

CI runs the suite on Windows PowerShell 5.1, PowerShell 7 on Windows, and PowerShell 7 on Ubuntu.

## Rules of the code

- **ASCII only in `.ps1`, `.psm1` and `.psd1` files.** Windows PowerShell 5.1 reads BOM-less UTF-8 as the ANSI code page. A test enforces this.
- **No PowerShell 7-only syntax:** no `??`, `?.`, ternaries, `&&` or `||`.
- **Lists from functions:** return them as `return , $list` and assign the result (`$x = Get-Thing`). Never wrap such a call in `@(...)` or pipe it directly, because PowerShell would nest or unroll the list.
- **Native arguments:** go through `ConvertTo-WsNativeArguments` (for `&` calls) or `Join-WsCommandLine` (for `Start-Process` and `ProcessStartInfo`). Windows PowerShell 5.1 drops embedded quotes otherwise. `NativeArgs.ps1` explains why.
- **`.ps1` agents** get the same escaped arguments as npm's `.ps1` shims, which forward them to a native program. A pure PowerShell agent that reads `$args` itself sees `\"` escapes on Windows PowerShell 5.1: run it through `powershell -File` in `command` instead.
- **Hooks never write to stdout and always exit 0.** Some agents feed hook output back to the model.
- **Agent flags and hook formats** must come from the agent's own docs. Link the page in your pull request.

## Try it without an agent CLI

Use `"agent": "demo"` in `winsquad.json`. `examples/demo-agent.ps1` acts like an agent: it writes a file, asks a question (which fires a toast) and finishes its turn. If you keep a throwaway repository under `.demo/` in this folder, git ignores it.

`WINSQUAD_NO_LAUNCH=1` makes `winsquad up` do everything except open the terminal, and `WINSQUAD_WT` points winsquad at another `wt.exe`. The tests use both.

## Pull requests

Keep them small, add a test, and describe what you checked by hand (Windows Terminal version, agent CLI and version).
