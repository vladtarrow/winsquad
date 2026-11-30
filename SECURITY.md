# Security

## What winsquad does on your machine

- **Runs commands you configure.** Each task's agent command from `winsquad.json` runs in its own pane. Treat a `winsquad.json` from someone else like a script from someone else: read it before you run `winsquad up`.
- **Writes these files and folders:**
  - git worktrees (by default in a sibling folder, `<repo>.winsquad\<task>`);
  - state under `<repo>\.git\winsquad\`;
  - a marked block in `<repo>\.git\info\exclude`;
  - inside each worktree, `.winsquad\prompt.md` and the agent's hook file: `.claude\settings.local.json`, `.gemini\settings.json` or `.github\hooks\winsquad.json`.

  It never edits a hook file that git tracks. `winsquad clean` removes the worktrees, the state and the hook files; it removes the exclude block once no squad is left.
- **Registers one registry key** for toasts: `HKCU\Software\Classes\AppUserModelId\winsquad`. It is per-user and needs no admin rights. `winsquad uninstall` removes it.
- **Changes your user PATH** only when you run `winsquad install`. `winsquad uninstall` undoes that.
- **Stops processes** only on `winsquad down` (or `clean --force`). It stops the pane processes it started (identified by PID plus process start time) and their child processes (identified by parent PID).
- **Makes no network calls.** There is no telemetry and no update check. Your agents make their own network calls, as they would without winsquad.

## Execution policy

`bin\winsquad.cmd` and the panes start PowerShell with `-ExecutionPolicy Bypass` for that process only. This lets winsquad run under the default `Restricted` policy without changing your settings. It does not change the policy for anything else.

## Reporting a problem

Please report security issues privately through GitHub's "Report a vulnerability" button on the repository's Security tab, not in a public issue. You should get an answer within a week.
