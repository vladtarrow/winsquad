**English** | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# winsquad

**Run a squad of coding agents in Windows Terminal panes, each in its own git worktree, with a toast when one needs you.** For Windows developers who run Claude Code, Codex CLI, Gemini CLI, Copilot CLI or aider side by side. Nothing to install: it is a PowerShell 5.1 module, and Windows already has PowerShell.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![winsquad up and winsquad status in Windows PowerShell, and the toast Windows showed](docs/demo.svg)

*Real output from a run on Windows 10 with the bundled demo agent ([`examples/demo-agent.ps1`](examples/demo-agent.ps1)) in place of a real agent CLI. The toast text is the one Windows stored in its notification history. That machine had no Windows Terminal, so winsquad opened one PowerShell window per task.*

## Quick start

Windows (PowerShell):

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux (needs `pwsh` 7 and `tmux`):

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` writes a `winsquad.json` with two example tasks. Edit the tasks before you run `winsquad up`. `winsquad install` puts winsquad on your PATH for good, and `winsquad doctor` checks your setup.

No agent CLI installed yet? Use `"agent": "demo"` to try the whole flow, toasts included.

## Features

- **A worktree per agent.** Each task gets its own branch (`squad/<task>`) and git worktree in a sibling folder (`<repo>.winsquad\<task>`), so agents never edit the same checkout.
- **A Windows Terminal grid.** `winsquad up` opens one pane per task through `wt.exe` (`new-tab`, `split-pane`, `--title`, `-d`).
  - Up to 4 panes per tab (2x2), more tasks go to new tabs; `--layout tabs` gives one tab per task.
  - Each pane gets its task's title and tab color.
- **Toasts when an agent needs you.** "api - claude is waiting for you", when it asks for a permission or finishes its turn, and when an agent exits. They use the WinRT interop built into Windows PowerShell 5.1, so there is no module to install.
- **Hooks set up for you.** winsquad wires Claude Code, Codex CLI, Gemini CLI, Copilot CLI and aider. It never edits a file that git tracks, and `winsquad clean` removes everything it added.
- **Prompts arrive exactly as written.** Windows PowerShell 5.1 drops embedded quotes when it starts a program. winsquad works around that, so quotes, backslashes, line breaks and non-ASCII text reach the agent intact. Tests check this with a real native program.
- **Status at a glance.** `winsquad status` shows each task's state (`working`, `needs you`, `your turn`, `exited`, `stopped`), commits, changed files and last activity. `--watch` refreshes it and `--json` scripts it.
- **Review and land.** `winsquad diff [task]` and `winsquad merge <task>` (`--commit` for work the agent left uncommitted, `--squash` for one commit) review and land the work. Then `winsquad down` stops the agents and `winsquad clean` removes the worktrees.
- **Secrets stay out of git.** `"copy": [".env"]` copies local files into every worktree and git-excludes them there, so neither an agent nor `merge --commit` can commit them.
- **Works where Windows Terminal is missing.** You get one PowerShell window per task. On Linux and macOS, winsquad uses tmux.
- **Works under the default "Restricted" execution policy.** `bin\winsquad.cmd` starts PowerShell with `-ExecutionPolicy Bypass` for that process only.

## Agents

| Agent | Starts as | Notifications winsquad sets up |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | `Notification` and `Stop` hooks in `.claude/settings.local.json` |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`, passed with `-c` for this run only (Codex ignores `notify` in project config) |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | `Notification` and `AfterAgent` hooks in `.gemini/settings.json` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | `notification` and `agentStop` hooks in `.github/hooks/winsquad.json` |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>` (one shot) | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | exit toast only: Cursor's docs do not confirm that its `stop` hook runs in the CLI |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode` (prompt stays in `.winsquad/prompt.md`) | exit toast only: plugin event names could not be verified |
| `shell` | a PowerShell prompt in the worktree | none |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | calls `winsquad notify` itself |

Anything else works too: set `"agent"` to a command line, or define your own agent under `"agents"`.

## Config

`winsquad.json` lives in the repository root. It is JSON with `//` comments allowed, and [a JSON schema](schema/winsquad.schema.json) gives your editor completion.

```jsonc
{
  "$schema": "https://raw.githubusercontent.com/vladtarrow/winsquad/main/schema/winsquad.schema.json",
  "name": "shop",
  "base": "main",
  "copy": [".env"],
  "agents": {
    "claude-opus": { "extends": "claude", "args": ["--model", "opus"] }
  },
  "tasks": [
    { "name": "api",   "agent": "claude-opus", "promptFile": "prompts/api.md" },
    { "name": "ui",    "agent": "codex",       "prompt": "Make the settings page work on phones." },
    { "name": "tests", "agent": "gemini",      "prompt": "Make the slowest tests faster." },
    { "name": "dev",   "agent": "shell",       "env": { "PORT": "3001" } }
  ]
}
```

| Key | What it does |
|---|---|
| `tasks[].name` | Task name: letters, digits, `.`, `_`, `-`. |
| `tasks[].agent` | A built-in agent (table above), one of your `agents`, or a command line. |
| `tasks[].prompt`, `tasks[].promptFile` | Starting prompt, as text or as a file. winsquad also writes it to `.winsquad/prompt.md` in the worktree. |
| `tasks[].branch` | Default `squad/<name>` (see `branchPrefix`). |
| `tasks[].args`, `tasks[].env`, `tasks[].color` | Extra agent arguments, environment variables and tab color. |
| `base` | Where task branches start. Default: the branch checked out in the main worktree. |
| `worktreeRoot` | Default: the sibling folder `<repo>.winsquad`. |
| `copy` | Untracked files to copy into every worktree, git-excluded there. |
| `layout`, `panesPerTab` | `grid` (default, 4 panes per tab) or `tabs`. |
| `terminal` | `auto` (default), `wt`, `windows` (one window per task) or `tmux`. |
| `notify` | `false` turns toasts off, or `{ "events": ["waiting", "done", "exit"] }`. |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`. `promptArgs` uses `{prompt}` and `{promptFile}`. |

All commands: `init`, `up`, `status`, `diff`, `merge`, `down`, `clean`, `doctor`, `notify`, `install`, `uninstall`. Run `winsquad help <command>` for one command's options.

## How it works

1. **`winsquad up`** reads `winsquad.json` and creates or reuses one worktree per task with `git worktree add`. It then writes the hook file for the task's agent and a launch spec under `.git\winsquad\`.
2. **It opens the panes.**
   - With Windows Terminal, it starts one `wt.exe` command. For four tasks the sub-commands are:
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - Without it, winsquad opens one `powershell.exe` window per task.
   - `winsquad up --dry-run` prints the exact command and changes nothing.
3. **Each pane runs `src\pane.ps1`.** It sets `WINSQUAD_TASK` and the task's environment, then starts the agent with the prompt as a single argument.
4. **The agent's hook calls `winsquad notify`.** That records the event for `winsquad status` and shows a toast through `Windows.UI.Notifications`. The toast's app id, `winsquad`, is registered once under `HKCU\Software\Classes\AppUserModelId`. The hook prints nothing and always exits 0, so it can never block or confuse the agent.
5. **`winsquad down`** stops each agent's process tree. The pane script then exits with 0, so Windows Terminal closes the pane.

## Compared with

Star counts as of 2026-11-30.

| Project | What it is | Windows | Notes |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) (29,015 stars) | Ghostty-based terminal with vertical tabs and notifications for AI coding agents | no (macOS only) | The inspiration for winsquad's "tell me when an agent needs me" toasts. |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad) (8,891 stars) | Go TUI that manages Claude Code, Codex, OpenCode and Amp sessions in worktrees | via WSL | Needs tmux (per its README). |
| [psmux/psmux](https://github.com/psmux/psmux) (3,917 stars) | tmux for PowerShell and Windows Terminal, written in Rust | yes | A terminal multiplexer, not an agent manager. |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd) (2,400 stars) | Native GUI client for the Herdr daemon: sessions, worktrees, agent activity | yes | A desktop app with its own daemon. |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal) (2,287 stars) | A fork of Windows Terminal with native agent integration | yes | Replaces your terminal. winsquad drives the Windows Terminal you already have. |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (467 stars), [mkurman/cmux-windows](https://github.com/mkurman/cmux-windows) (279 stars) | Windows agent workspaces / terminals | yes | New apps to install. |

**winsquad's angle:** there is no new terminal, app or daemon. It is a few PowerShell files that drive the Windows Terminal, git and agent CLIs you already have, plus a config file you can commit so your team gets the same squad.

## FAQ

**Does winsquad send data anywhere?** No. It makes no network calls and has no telemetry. Your agents talk to their providers as usual.

**What does it change on my machine?** It creates worktrees in `<repo>.winsquad\`, state in `.git\winsquad\`, a marked block in `.git\info\exclude`, hook files in the worktrees, and one registry key for the toast app name. `winsquad clean` and `winsquad uninstall` remove them. [SECURITY.md](SECURITY.md) lists everything.

**Is it safe to run someone else's `winsquad.json`?** Only if you trust it. Like a script, it decides which commands run in each pane.

**Does it approve permission prompts for my agents?** No. winsquad tells you that an agent is waiting. Approving is up to you, in the agent's own pane.

**I got no toast.** Run `winsquad notify --test`. Then check Windows Settings > System > Notifications and Focus assist. Toasts need Windows PowerShell 5.1, which every Windows 10 and 11 has.

**Why can't I click the toast to jump to the pane?** That is not built yet. The toast says which task needs you, and the pane title and tab color match it.

**How was this tested?** CI runs the test suite on Windows PowerShell 5.1, PowerShell 7 on Windows and PowerShell 7 on Ubuntu.
- **Windows Terminal grids:** the build machine has no Windows Terminal. The grids are tested by checking the exact argv that a stand-in `wt.exe` receives.
- **The fallback** (one window per task) and **toasts** were run for real on Windows 10.
- **Agent hooks** follow each agent's current docs, linked in the table above.

**Is this the Windows Terminal backend that [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384) asks for?** No. That issue asks Claude Code's own agent teams to use Windows Terminal panes. winsquad is a separate launcher that works with any agent CLI.

**Linux and macOS?** They work through tmux, and notifications through `notify-send` where it exists. They get less testing than Windows, which is what winsquad is for.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). The rules that matter most:
- keep every `.ps1` file ASCII;
- keep Windows PowerShell 5.1 syntax;
- check agent flags against the agent's docs.

Run the tests with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## License

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Credits

- [cmux](https://github.com/manaflow-ai/cmux) showed how much agent notifications matter. winsquad shares no code with it.
- [claude-squad](https://github.com/smtg-ai/claude-squad) popularised one worktree per agent.
- [Windows Terminal](https://github.com/microsoft/terminal)'s command line (`wt.exe`) makes the panes possible.
- The hook formats come from the documentation of [Claude Code](https://code.claude.com/docs/en/hooks), [Codex CLI](https://github.com/openai/codex), [Gemini CLI](https://geminicli.com/docs/hooks/), [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) and [aider](https://aider.chat/docs/usage/notifications.html).
