[English](README.md) | **简体中文** | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# winsquad

**在 Windows Terminal 窗格中运行一组编码智能体，每个智能体使用各自的 git worktree，有智能体需要你时弹出通知。** 面向同时运行 Claude Code、Codex CLI、Gemini CLI、Copilot CLI 或 aider 的 Windows 开发者。无需安装任何东西：它是一个 PowerShell 5.1 模块，而 Windows 本来就带有 PowerShell。

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![Windows PowerShell 中的 winsquad up 和 winsquad status，以及 Windows 弹出的通知](docs/demo.svg)

*在 Windows 10 上实际运行的输出，用自带的演示智能体（[`examples/demo-agent.ps1`](examples/demo-agent.ps1)）代替真实的智能体 CLI。通知文字取自 Windows 通知历史中保存的内容。那台机器没有 Windows Terminal，所以 winsquad 为每个任务打开了一个 PowerShell 窗口。*

## 快速开始

Windows（PowerShell）：

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux（需要 `pwsh` 7 和 `tmux`）：

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` 会写入一个带有两个示例任务的 `winsquad.json`。运行 `winsquad up` 之前请先修改这些任务。`winsquad install` 会把 winsquad 永久加入 PATH，`winsquad doctor` 会检查你的环境。

还没有安装任何智能体 CLI？用 `"agent": "demo"` 就能试用完整流程，包括通知。

## 功能

- **每个智能体一个 worktree。** 每个任务都有自己的分支（`squad/<task>`）和位于同级目录（`<repo>.winsquad\<task>`）的 git worktree，所以智能体不会改到同一份检出。
- **Windows Terminal 网格。** `winsquad up` 通过 `wt.exe`（`new-tab`、`split-pane`、`--title`、`-d`）为每个任务打开一个窗格。
  - 每个标签页最多 4 个窗格（2x2），更多的任务放到新标签页；`--layout tabs` 则每个任务一个标签页。
  - 每个窗格都带有该任务的标题和标签页颜色。
- **智能体需要你时弹出通知。** 例如“api - claude is waiting for you”，在它请求权限、完成一轮操作以及智能体退出时触发。通知使用 Windows PowerShell 5.1 内置的 WinRT 互操作，无需安装任何模块。
- **自动配置钩子。** winsquad 会为 Claude Code、Codex CLI、Gemini CLI、Copilot CLI 和 aider 配置钩子。它从不修改 git 跟踪的文件，`winsquad clean` 会删除它添加的所有内容。
- **提示词原样送达。** Windows PowerShell 5.1 启动程序时会丢掉嵌入的引号。winsquad 绕过了这个问题，所以引号、反斜杠、换行和非 ASCII 文本都能完整送达智能体。测试用真实的原生程序验证了这一点。
- **状态一目了然。** `winsquad status` 显示每个任务的状态（`working`、`needs you`、`your turn`、`exited`、`stopped`）、提交数、改动的文件和最近活动。`--watch` 会持续刷新，`--json` 便于脚本处理。
- **审查并合入。** `winsquad diff [task]` 和 `winsquad merge <task>`（智能体留下未提交的改动时用 `--commit`，合并为一个提交时用 `--squash`）用于审查并合入成果。之后 `winsquad down` 停止智能体，`winsquad clean` 删除 worktree。
- **密钥不进 git。** `"copy": [".env"]` 会把本地文件复制到每个 worktree，并在那里用 git 排除，所以智能体和 `merge --commit` 都无法提交它们。
- **没有 Windows Terminal 也能用。** 每个任务一个 PowerShell 窗口。在 Linux 和 macOS 上，winsquad 使用 tmux。
- **在默认的 "Restricted" 执行策略下也能用。** `bin\winsquad.cmd` 仅为该进程以 `-ExecutionPolicy Bypass` 启动 PowerShell。

## 智能体

| 智能体 | 启动方式 | winsquad 配置的通知 |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | `.claude/settings.local.json` 中的 `Notification` 和 `Stop` 钩子 |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`，仅在本次运行中通过 `-c` 传入（Codex 会忽略项目配置中的 `notify`） |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | `.gemini/settings.json` 中的 `Notification` 和 `AfterAgent` 钩子 |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | `.github/hooks/winsquad.json` 中的 `notification` 和 `agentStop` 钩子 |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>`（一次性） | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | 仅退出通知：Cursor 的文档没有确认其 `stop` 钩子会在 CLI 中运行 |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode`（提示词保留在 `.winsquad/prompt.md` 中） | 仅退出通知：无法核实插件的事件名称 |
| `shell` | worktree 中的 PowerShell 提示符 | 无 |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | 自己调用 `winsquad notify` |

其他智能体也可以：把 `"agent"` 设为一条命令行，或在 `"agents"` 下定义你自己的智能体。

## 配置

`winsquad.json` 位于仓库根目录。它是允许使用 `//` 注释的 JSON，[JSON schema](schema/winsquad.schema.json) 可以让编辑器提供补全。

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

| 键 | 作用 |
|---|---|
| `tasks[].name` | 任务名称：字母、数字、`.`、`_`、`-`。 |
| `tasks[].agent` | 内置智能体（见上表）、你自己定义的某个 `agents`，或一条命令行。 |
| `tasks[].prompt`、`tasks[].promptFile` | 起始提示词，可以是文本或文件。winsquad 还会把它写入 worktree 中的 `.winsquad/prompt.md`。 |
| `tasks[].branch` | 默认为 `squad/<name>`（见 `branchPrefix`）。 |
| `tasks[].args`、`tasks[].env`、`tasks[].color` | 额外的智能体参数、环境变量和标签页颜色。 |
| `base` | 任务分支的起点。默认：主 worktree 中检出的分支。 |
| `worktreeRoot` | 默认：同级文件夹 `<repo>.winsquad`。 |
| `copy` | 要复制到每个 worktree 的未跟踪文件，并在那里被 git 排除。 |
| `layout`、`panesPerTab` | `grid`（默认，每个标签页 4 个窗格）或 `tabs`。 |
| `terminal` | `auto`（默认）、`wt`、`windows`（每个任务一个窗口）或 `tmux`。 |
| `notify` | `false` 关闭通知，或 `{ "events": ["waiting", "done", "exit"] }`。 |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`。`promptArgs` 使用 `{prompt}` 和 `{promptFile}`。 |

所有命令：`init`、`up`、`status`、`diff`、`merge`、`down`、`clean`、`doctor`、`notify`、`install`、`uninstall`。运行 `winsquad help <command>` 查看单个命令的选项。

## 工作原理

1. **`winsquad up`** 读取 `winsquad.json`，用 `git worktree add` 为每个任务创建或复用一个 worktree。然后写入该任务所用智能体的钩子文件，以及 `.git\winsquad\` 下的启动规格。
2. **它打开窗格。**
   - 有 Windows Terminal 时，它启动一条 `wt.exe` 命令。四个任务时，子命令如下：
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - 没有时，winsquad 为每个任务打开一个 `powershell.exe` 窗口。
   - `winsquad up --dry-run` 会打印确切的命令，不做任何改动。
3. **每个窗格运行 `src\pane.ps1`。** 它设置 `WINSQUAD_TASK` 和该任务的环境变量，然后把提示词作为单个参数来启动智能体。
4. **智能体的钩子调用 `winsquad notify`。** 它会记录事件供 `winsquad status` 使用，并通过 `Windows.UI.Notifications` 显示通知。通知的应用 id `winsquad` 只需在 `HKCU\Software\Classes\AppUserModelId` 下注册一次。钩子不输出任何内容且始终以 0 退出，所以不会阻塞或干扰智能体。
5. **`winsquad down`** 停止每个智能体的进程树。随后窗格脚本以 0 退出，Windows Terminal 因此关闭该窗格。

## 与其他项目对比

星标数截至 2026-11-30。

| 项目 | 它是什么 | Windows | 备注 |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux)（29,015 stars） | 基于 Ghostty 的终端，带垂直标签页和面向 AI 编码智能体的通知 | 否（仅 macOS） | winsquad“智能体需要我时通知我”这类通知的灵感来源。 |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad)（8,891 stars） | 用 Go 编写的 TUI，在 worktree 中管理 Claude Code、Codex、OpenCode 和 Amp 会话 | 通过 WSL | 需要 tmux（据其 README）。 |
| [psmux/psmux](https://github.com/psmux/psmux)（3,917 stars） | 面向 PowerShell 和 Windows Terminal 的 tmux，用 Rust 编写 | 是 | 是终端复用器，不是智能体管理器。 |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd)（2,400 stars） | Herdr 守护进程的原生 GUI 客户端：会话、worktree、智能体活动 | 是 | 带有自己守护进程的桌面应用。 |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal)（2,287 stars） | Windows Terminal 的一个分支，原生集成智能体 | 是 | 会替换你的终端。winsquad 驱动的是你已有的 Windows Terminal。 |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux)（467 stars）、[mkurman/cmux-windows](https://github.com/mkurman/cmux-windows)（279 stars） | Windows 智能体工作区 / 终端 | 是 | 需要安装的新应用。 |

**winsquad 的思路：** 不引入新的终端、应用或守护进程。它只是几个 PowerShell 文件，驱动你已有的 Windows Terminal、git 和智能体 CLI，外加一个可以提交的配置文件，让你的团队得到同样的一组智能体。

## 常见问题

**winsquad 会把数据发送到别处吗？** 不会。它不发起任何网络调用，也没有遥测。你的智能体照常与各自的服务商通信。

**它会改动我机器上的什么？** 它会在 `<repo>.winsquad\` 中创建 worktree，在 `.git\winsquad\` 中保存状态，在 `.git\info\exclude` 中加入一个带标记的块，在各 worktree 中放置钩子文件，并为通知的应用名称添加一个注册表项。`winsquad clean` 和 `winsquad uninstall` 会删除这些内容。[SECURITY.md](SECURITY.md) 列出了全部内容。

**运行别人的 `winsquad.json` 安全吗？** 只有在你信任它的情况下才安全。和脚本一样，它决定每个窗格中运行哪些命令。

**它会替我的智能体批准权限请求吗？** 不会。winsquad 只告诉你某个智能体在等待。批准由你自己在该智能体的窗格中完成。

**我没收到通知。** 运行 `winsquad notify --test`。然后检查 Windows 设置 > 系统 > 通知和专注助手。通知需要 Windows PowerShell 5.1，所有 Windows 10 和 11 都自带。

**为什么点击通知不能跳转到对应窗格？** 这个功能还没做。通知会说明哪个任务需要你，而且窗格标题和标签页颜色与之对应。

**是如何测试的？** CI 在 Windows PowerShell 5.1、Windows 上的 PowerShell 7 和 Ubuntu 上的 PowerShell 7 中运行测试套件。
- **Windows Terminal 网格：** 构建机器上没有 Windows Terminal。网格的测试方式是检查替身 `wt.exe` 收到的确切 argv。
- **回退方案**（每个任务一个窗口）和**通知**已在 Windows 10 上真实运行过。
- **智能体钩子** 遵循各智能体当前的文档，链接见上方表格。

**这是 [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384) 所要求的 Windows Terminal 后端吗？** 不是。那个 issue 要求 Claude Code 自己的智能体团队使用 Windows Terminal 窗格。winsquad 是一个独立的启动器，适用于任何智能体 CLI。

**Linux 和 macOS 呢？** 它们通过 tmux 工作，通知则在有 `notify-send` 的地方通过它发送。它们得到的测试比 Windows 少，而 winsquad 本来就是为 Windows 而做的。

## 贡献

欢迎提交 issue 和 pull request。见 [CONTRIBUTING.md](CONTRIBUTING.md)。最重要的规则：
- 保持每个 `.ps1` 文件为 ASCII；
- 保持 Windows PowerShell 5.1 语法；
- 对照智能体的文档核对智能体的参数。

运行测试：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## 许可证

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## 致谢

- [cmux](https://github.com/manaflow-ai/cmux) 让人看到智能体通知有多重要。winsquad 与它没有共用任何代码。
- [claude-squad](https://github.com/smtg-ai/claude-squad) 让“每个智能体一个 worktree”流行起来。
- [Windows Terminal](https://github.com/microsoft/terminal) 的命令行（`wt.exe`）使这些窗格成为可能。
- 钩子格式来自 [Claude Code](https://code.claude.com/docs/en/hooks)、[Codex CLI](https://github.com/openai/codex)、[Gemini CLI](https://geminicli.com/docs/hooks/)、[GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) 和 [aider](https://aider.chat/docs/usage/notifications.html) 的文档。
