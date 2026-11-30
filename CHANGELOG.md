# Changelog

## 0.1.0 - 2026-11-30

First release.

- `winsquad up`: a git worktree and branch per task, then one pane per agent.
  - With Windows Terminal: a grid of up to 4 panes per tab, built with `wt.exe` `new-tab` / `split-pane`.
  - Without it: one PowerShell window per task.
  - On Linux and macOS: tmux.
- Toasts when an agent needs you, through Windows PowerShell's WinRT interop, with no modules to install.
  - Hooks for Claude Code (Notification, Stop), Codex CLI (`notify`), Gemini CLI (Notification, AfterAgent), Copilot CLI (notification, agentStop) and aider (`--notifications-command`).
- `status` (with `--watch` and `--json`), `diff`, `merge` (`--commit`, `--squash`), `down`, `clean`, `init`, `doctor`, `install`, `uninstall`.
- Starting prompts reach the agent byte for byte on Windows PowerShell 5.1, including quotes, backslashes, line breaks and non-ASCII text.
