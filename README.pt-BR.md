[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | **Português**

# winsquad

**Rode um esquadrão de agentes de código em painéis do Windows Terminal, cada um no seu próprio git worktree, com um toast quando um deles precisar de você.** Para desenvolvedores Windows que usam Claude Code, Codex CLI, Gemini CLI, Copilot CLI ou aider lado a lado. Não há nada para instalar: é um módulo PowerShell 5.1, e o Windows já vem com PowerShell.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![winsquad up e winsquad status no Windows PowerShell, e o toast que o Windows exibiu](docs/demo.svg)

*Saída real de uma execução no Windows 10 com o agente de demonstração incluído ([`examples/demo-agent.ps1`](examples/demo-agent.ps1)) no lugar de uma CLI de agente de verdade. O texto do toast é o que o Windows guardou no histórico de notificações. Essa máquina não tinha Windows Terminal, então o winsquad abriu uma janela do PowerShell por tarefa.*

## Início rápido

Windows (PowerShell):

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux (precisa de `pwsh` 7 e `tmux`):

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` grava um `winsquad.json` com duas tarefas de exemplo. Edite as tarefas antes de rodar `winsquad up`. `winsquad install` coloca o winsquad no seu PATH de forma definitiva, e `winsquad doctor` verifica a sua configuração.

Ainda não tem nenhuma CLI de agente instalada? Use `"agent": "demo"` para experimentar o fluxo completo, toasts incluídos.

## Recursos

- **Um worktree por agente.** Cada tarefa ganha o próprio branch (`squad/<task>`) e o próprio git worktree numa pasta irmã (`<repo>.winsquad\<task>`), então os agentes nunca editam o mesmo checkout.
- **Uma grade no Windows Terminal.** `winsquad up` abre um painel por tarefa através do `wt.exe` (`new-tab`, `split-pane`, `--title`, `-d`).
  - Até 4 painéis por aba (2x2); as demais tarefas vão para novas abas; `--layout tabs` dá uma aba por tarefa.
  - Cada painel recebe o título e a cor de aba da sua tarefa.
- **Toasts quando um agente precisa de você.** "api - claude is waiting for you", quando ele pede uma permissão ou termina o seu turno, e quando um agente encerra. Eles usam a interoperabilidade WinRT embutida no Windows PowerShell 5.1, então não há módulo para instalar.
- **Hooks configurados para você.** O winsquad conecta Claude Code, Codex CLI, Gemini CLI, Copilot CLI e aider. Ele nunca edita um arquivo rastreado pelo git, e `winsquad clean` remove tudo o que ele adicionou.
- **Os prompts chegam exatamente como foram escritos.** O Windows PowerShell 5.1 descarta as aspas embutidas ao iniciar um programa. O winsquad contorna isso, então aspas, barras invertidas, quebras de linha e texto não ASCII chegam intactos ao agente. Os testes verificam isso com um programa nativo de verdade.
- **Status num relance.** `winsquad status` mostra o estado de cada tarefa (`working`, `needs you`, `your turn`, `exited`, `stopped`), commits, arquivos alterados e a última atividade. `--watch` o atualiza continuamente e `--json` permite usá-lo em scripts.
- **Revise e integre.** `winsquad diff [task]` e `winsquad merge <task>` (`--commit` para o trabalho que o agente deixou sem commit, `--squash` para um único commit) servem para revisar e integrar o trabalho. Depois, `winsquad down` para os agentes e `winsquad clean` remove os worktrees.
- **Segredos ficam fora do git.** `"copy": [".env"]` copia arquivos locais para cada worktree e os exclui do git ali, de modo que nem um agente nem `merge --commit` consigam fazer commit deles.
- **Funciona onde o Windows Terminal não existe.** Você recebe uma janela do PowerShell por tarefa. No Linux e no macOS, o winsquad usa o tmux.
- **Funciona com a política de execução padrão "Restricted".** `bin\winsquad.cmd` inicia o PowerShell com `-ExecutionPolicy Bypass` somente para aquele processo.

## Agentes

| Agente | Inicia como | Notificações que o winsquad configura |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | Hooks `Notification` e `Stop` em `.claude/settings.local.json` |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`, passado com `-c` somente nesta execução (o Codex ignora `notify` na configuração do projeto) |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | Hooks `Notification` e `AfterAgent` em `.gemini/settings.json` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | Hooks `notification` e `agentStop` em `.github/hooks/winsquad.json` |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>` (execução única) | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | somente o toast de saída: a documentação do Cursor não confirma que o hook `stop` rode na CLI |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode` (o prompt fica em `.winsquad/prompt.md`) | somente o toast de saída: não foi possível verificar os nomes de eventos dos plugins |
| `shell` | um prompt do PowerShell no worktree | nenhuma |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | chama `winsquad notify` por conta própria |

Qualquer outro também funciona: defina `"agent"` como uma linha de comando ou defina o seu próprio agente em `"agents"`.

## Configuração

O `winsquad.json` fica na raiz do repositório. É JSON com comentários `//` permitidos, e [um JSON schema](schema/winsquad.schema.json) dá autocompletar ao seu editor.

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

| Chave | O que faz |
|---|---|
| `tasks[].name` | Nome da tarefa: letras, dígitos, `.`, `_`, `-`. |
| `tasks[].agent` | Um agente embutido (tabela acima), um dos seus `agents` ou uma linha de comando. |
| `tasks[].prompt`, `tasks[].promptFile` | Prompt inicial, como texto ou como arquivo. O winsquad também o grava em `.winsquad/prompt.md` no worktree. |
| `tasks[].branch` | Padrão `squad/<name>` (veja `branchPrefix`). |
| `tasks[].args`, `tasks[].env`, `tasks[].color` | Argumentos extras do agente, variáveis de ambiente e cor da aba. |
| `base` | De onde os branches das tarefas partem. Padrão: o branch com checkout no worktree principal. |
| `worktreeRoot` | Padrão: a pasta irmã `<repo>.winsquad`. |
| `copy` | Arquivos não rastreados a copiar para cada worktree, excluídos do git ali. |
| `layout`, `panesPerTab` | `grid` (padrão, 4 painéis por aba) ou `tabs`. |
| `terminal` | `auto` (padrão), `wt`, `windows` (uma janela por tarefa) ou `tmux`. |
| `notify` | `false` desativa os toasts, ou `{ "events": ["waiting", "done", "exit"] }`. |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`. `promptArgs` usa `{prompt}` e `{promptFile}`. |

Todos os comandos: `init`, `up`, `status`, `diff`, `merge`, `down`, `clean`, `doctor`, `notify`, `install`, `uninstall`. Rode `winsquad help <command>` para ver as opções de um comando.

## Como funciona

1. **`winsquad up`** lê o `winsquad.json` e cria ou reaproveita um worktree por tarefa com `git worktree add`. Em seguida, grava o arquivo de hook do agente da tarefa e uma especificação de execução em `.git\winsquad\`.
2. **Ele abre os painéis.**
   - Com o Windows Terminal, inicia um único comando `wt.exe`. Para quatro tarefas, os subcomandos são:
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - Sem ele, o winsquad abre uma janela do `powershell.exe` por tarefa.
   - `winsquad up --dry-run` imprime o comando exato e não altera nada.
3. **Cada painel executa `src\pane.ps1`.** Ele define `WINSQUAD_TASK` e o ambiente da tarefa, e depois inicia o agente com o prompt como um único argumento.
4. **O hook do agente chama `winsquad notify`.** Isso registra o evento para o `winsquad status` e mostra um toast por meio de `Windows.UI.Notifications`. O app id do toast, `winsquad`, é registrado uma única vez em `HKCU\Software\Classes\AppUserModelId`. O hook não imprime nada e sempre sai com 0, então nunca pode bloquear nem confundir o agente.
5. **`winsquad down`** encerra a árvore de processos de cada agente. O script do painel então sai com 0, e o Windows Terminal fecha o painel.

## Comparação

Contagem de estrelas em 2026-11-30.

| Projeto | O que é | Windows | Observações |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) (29,015 stars) | Terminal baseado no Ghostty, com abas verticais e notificações para agentes de código com IA | não (somente macOS) | A inspiração para os toasts "avise-me quando um agente precisar de mim" do winsquad. |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad) (8,891 stars) | TUI em Go que gerencia sessões do Claude Code, Codex, OpenCode e Amp em worktrees | via WSL | Precisa do tmux (segundo o README). |
| [psmux/psmux](https://github.com/psmux/psmux) (3,917 stars) | tmux para PowerShell e Windows Terminal, escrito em Rust | sim | Um multiplexador de terminal, não um gerenciador de agentes. |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd) (2,400 stars) | Cliente GUI nativo para o daemon Herdr: sessões, worktrees, atividade dos agentes | sim | Um aplicativo desktop com o próprio daemon. |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal) (2,287 stars) | Um fork do Windows Terminal com integração nativa de agentes | sim | Substitui o seu terminal. O winsquad controla o Windows Terminal que você já tem. |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (467 stars), [mkurman/cmux-windows](https://github.com/mkurman/cmux-windows) (279 stars) | Espaços de trabalho / terminais de agentes para Windows | sim | Aplicativos novos para instalar. |

**A proposta do winsquad:** não há terminal, aplicativo ou daemon novo. São alguns arquivos PowerShell que controlam o Windows Terminal, o git e as CLIs de agentes que você já tem, mais um arquivo de configuração que você pode versionar para que a sua equipe tenha o mesmo esquadrão.

## Perguntas frequentes

**O winsquad envia dados para algum lugar?** Não. Ele não faz chamadas de rede e não tem telemetria. Os seus agentes falam com os respectivos provedores como de costume.

**O que ele altera na minha máquina?** Ele cria worktrees em `<repo>.winsquad\`, o estado em `.git\winsquad\`, um bloco marcado em `.git\info\exclude`, arquivos de hook nos worktrees e uma chave de registro para o nome do app do toast. `winsquad clean` e `winsquad uninstall` removem tudo isso. O [SECURITY.md](SECURITY.md) lista tudo.

**É seguro rodar o `winsquad.json` de outra pessoa?** Só se você confiar nele. Como um script, ele decide quais comandos rodam em cada painel.

**Ele aprova os pedidos de permissão dos meus agentes?** Não. O winsquad avisa que um agente está esperando. Aprovar cabe a você, no painel do próprio agente.

**Não recebi nenhum toast.** Rode `winsquad notify --test`. Depois verifique Configurações do Windows > Sistema > Notificações e Assistente de foco. Os toasts precisam do Windows PowerShell 5.1, que todo Windows 10 e 11 tem.

**Por que não consigo clicar no toast para ir até o painel?** Isso ainda não foi feito. O toast diz qual tarefa precisa de você, e o título do painel e a cor da aba correspondem a ela.

**Como isto foi testado?** A CI roda a suíte de testes no Windows PowerShell 5.1, no PowerShell 7 no Windows e no PowerShell 7 no Ubuntu.
- **Grades do Windows Terminal:** a máquina de build não tem Windows Terminal. As grades são testadas conferindo o argv exato que um `wt.exe` de teste recebe.
- **O fallback** (uma janela por tarefa) e os **toasts** foram executados de verdade no Windows 10.
- **Os hooks dos agentes** seguem a documentação atual de cada agente, com links na tabela acima.

**Este é o backend de Windows Terminal que o [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384) pede?** Não. Essa issue pede que as agent teams do próprio Claude Code usem painéis do Windows Terminal. O winsquad é um launcher separado que funciona com qualquer CLI de agente.

**Linux e macOS?** Funcionam por meio do tmux, e as notificações por `notify-send` onde ele existir. Recebem menos testes que o Windows, que é para quem o winsquad foi feito.

## Contribuindo

Issues e pull requests são bem-vindos. Veja o [CONTRIBUTING.md](CONTRIBUTING.md). As regras mais importantes:
- mantenha todo arquivo `.ps1` em ASCII;
- mantenha a sintaxe do Windows PowerShell 5.1;
- confira as flags dos agentes na documentação do agente.

Rode os testes com:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## Licença

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Créditos

- O [cmux](https://github.com/manaflow-ai/cmux) mostrou o quanto as notificações de agentes importam. O winsquad não compartilha código com ele.
- O [claude-squad](https://github.com/smtg-ai/claude-squad) popularizou um worktree por agente.
- A linha de comando do [Windows Terminal](https://github.com/microsoft/terminal) (`wt.exe`) torna os painéis possíveis.
- Os formatos de hook vêm da documentação do [Claude Code](https://code.claude.com/docs/en/hooks), do [Codex CLI](https://github.com/openai/codex), do [Gemini CLI](https://geminicli.com/docs/hooks/), do [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) e do [aider](https://aider.chat/docs/usage/notifications.html).
