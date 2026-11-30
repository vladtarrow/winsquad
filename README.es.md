[English](README.md) | [简体中文](README.zh-CN.md) | **Español** | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# winsquad

**Ejecuta un escuadrón de agentes de programación en paneles de Windows Terminal, cada uno en su propio git worktree, y recibe una notificación cuando uno te necesita.** Para desarrolladores en Windows que usan Claude Code, Codex CLI, Gemini CLI, Copilot CLI o aider en paralelo. No hay nada que instalar: es un módulo de PowerShell 5.1, y Windows ya incluye PowerShell.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![winsquad up y winsquad status en Windows PowerShell, y la notificación que mostró Windows](docs/demo.svg)

*Salida real de una ejecución en Windows 10 con el agente de demostración incluido ([`examples/demo-agent.ps1`](examples/demo-agent.ps1)) en lugar de un CLI de agente real. El texto de la notificación es el que Windows guardó en su historial de notificaciones. Esa máquina no tenía Windows Terminal, así que winsquad abrió una ventana de PowerShell por tarea.*

## Inicio rápido

Windows (PowerShell):

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux (requiere `pwsh` 7 y `tmux`):

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` escribe un `winsquad.json` con dos tareas de ejemplo. Edita las tareas antes de ejecutar `winsquad up`. `winsquad install` añade winsquad al PATH de forma permanente, y `winsquad doctor` revisa tu configuración.

¿Aún no tienes ningún CLI de agente instalado? Usa `"agent": "demo"` para probar todo el flujo, notificaciones incluidas.

## Características

- **Un worktree por agente.** Cada tarea tiene su propia rama (`squad/<task>`) y su propio git worktree en una carpeta hermana (`<repo>.winsquad\<task>`), así que los agentes nunca editan la misma copia de trabajo.
- **Una cuadrícula de Windows Terminal.** `winsquad up` abre un panel por tarea mediante `wt.exe` (`new-tab`, `split-pane`, `--title`, `-d`).
  - Hasta 4 paneles por pestaña (2x2); las tareas adicionales van a pestañas nuevas; `--layout tabs` da una pestaña por tarea.
  - Cada panel recibe el título y el color de pestaña de su tarea.
- **Notificaciones cuando un agente te necesita.** "api - claude is waiting for you", cuando pide un permiso o termina su turno, y cuando un agente termina. Usan la interoperabilidad con WinRT integrada en Windows PowerShell 5.1, así que no hay ningún módulo que instalar.
- **Hooks configurados por ti.** winsquad configura Claude Code, Codex CLI, Gemini CLI, Copilot CLI y aider. Nunca edita un archivo que git rastrea, y `winsquad clean` elimina todo lo que añadió.
- **Los prompts llegan tal como los escribiste.** Windows PowerShell 5.1 pierde las comillas incluidas en el texto cuando inicia un programa. winsquad lo soluciona, de modo que comillas, barras invertidas, saltos de línea y texto no ASCII llegan intactos al agente. Las pruebas lo comprueban con un programa nativo real.
- **Estado de un vistazo.** `winsquad status` muestra el estado de cada tarea (`working`, `needs you`, `your turn`, `exited`, `stopped`), los commits, los archivos modificados y la última actividad. `--watch` lo actualiza y `--json` permite usarlo en scripts.
- **Revisar e integrar.** `winsquad diff [task]` y `winsquad merge <task>` (`--commit` para el trabajo que el agente dejó sin confirmar, `--squash` para un solo commit) sirven para revisar e integrar el trabajo. Después, `winsquad down` detiene los agentes y `winsquad clean` elimina los worktrees.
- **Los secretos se quedan fuera de git.** `"copy": [".env"]` copia archivos locales a cada worktree y los excluye de git allí, de modo que ni un agente ni `merge --commit` pueden confirmarlos.
- **Funciona donde falta Windows Terminal.** Obtienes una ventana de PowerShell por tarea. En Linux y macOS, winsquad usa tmux.
- **Funciona con la política de ejecución "Restricted" por defecto.** `bin\winsquad.cmd` inicia PowerShell con `-ExecutionPolicy Bypass` solo para ese proceso.

## Agentes

| Agente | Se inicia como | Notificaciones que configura winsquad |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | hooks `Notification` y `Stop` en `.claude/settings.local.json` |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`, pasado con `-c` solo para esta ejecución (Codex ignora `notify` en la configuración del proyecto) |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | hooks `Notification` y `AfterAgent` en `.gemini/settings.json` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | hooks `notification` y `agentStop` en `.github/hooks/winsquad.json` |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>` (una sola vez) | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | solo notificación de salida: la documentación de Cursor no confirma que su hook `stop` se ejecute en el CLI |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode` (el prompt queda en `.winsquad/prompt.md`) | solo notificación de salida: no se pudieron verificar los nombres de eventos de los plugins |
| `shell` | un prompt de PowerShell en el worktree | ninguna |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | llama él mismo a `winsquad notify` |

Cualquier otro también funciona: define `"agent"` como una línea de comandos, o define tu propio agente en `"agents"`.

## Configuración

`winsquad.json` está en la raíz del repositorio. Es JSON con comentarios `//` permitidos, y [un esquema JSON](schema/winsquad.schema.json) da autocompletado a tu editor.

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

| Clave | Qué hace |
|---|---|
| `tasks[].name` | Nombre de la tarea: letras, dígitos, `.`, `_`, `-`. |
| `tasks[].agent` | Un agente integrado (tabla anterior), uno de tus `agents` o una línea de comandos. |
| `tasks[].prompt`, `tasks[].promptFile` | Prompt inicial, como texto o como archivo. winsquad también lo escribe en `.winsquad/prompt.md` dentro del worktree. |
| `tasks[].branch` | Por defecto `squad/<name>` (véase `branchPrefix`). |
| `tasks[].args`, `tasks[].env`, `tasks[].color` | Argumentos adicionales del agente, variables de entorno y color de pestaña. |
| `base` | Desde dónde parten las ramas de las tareas. Por defecto: la rama activa en el worktree principal. |
| `worktreeRoot` | Por defecto: la carpeta hermana `<repo>.winsquad`. |
| `copy` | Archivos sin rastrear que se copian a cada worktree y se excluyen de git allí. |
| `layout`, `panesPerTab` | `grid` (por defecto, 4 paneles por pestaña) o `tabs`. |
| `terminal` | `auto` (por defecto), `wt`, `windows` (una ventana por tarea) o `tmux`. |
| `notify` | `false` desactiva las notificaciones, o `{ "events": ["waiting", "done", "exit"] }`. |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`. `promptArgs` usa `{prompt}` y `{promptFile}`. |

Todos los comandos: `init`, `up`, `status`, `diff`, `merge`, `down`, `clean`, `doctor`, `notify`, `install`, `uninstall`. Ejecuta `winsquad help <command>` para ver las opciones de un comando.

## Cómo funciona

1. **`winsquad up`** lee `winsquad.json` y crea o reutiliza un worktree por tarea con `git worktree add`. Después escribe el archivo de hooks del agente de la tarea y una especificación de lanzamiento en `.git\winsquad\`.
2. **Abre los paneles.**
   - Con Windows Terminal, inicia un único comando `wt.exe`. Para cuatro tareas, los subcomandos son:
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - Sin él, winsquad abre una ventana de `powershell.exe` por tarea.
   - `winsquad up --dry-run` imprime el comando exacto y no cambia nada.
3. **Cada panel ejecuta `src\pane.ps1`.** Define `WINSQUAD_TASK` y el entorno de la tarea, y luego inicia el agente con el prompt como un único argumento.
4. **El hook del agente llama a `winsquad notify`.** Eso registra el evento para `winsquad status` y muestra una notificación mediante `Windows.UI.Notifications`. El id de aplicación de la notificación, `winsquad`, se registra una sola vez en `HKCU\Software\Classes\AppUserModelId`. El hook no imprime nada y siempre termina con 0, así que nunca puede bloquear ni confundir al agente.
5. **`winsquad down`** detiene el árbol de procesos de cada agente. Entonces el script del panel termina con 0, así que Windows Terminal cierra el panel.

## Comparación

Número de estrellas a fecha de 2026-11-30.

| Proyecto | Qué es | Windows | Notas |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) (29,015 estrellas) | Terminal basada en Ghostty con pestañas verticales y notificaciones para agentes de programación con IA | no (solo macOS) | La inspiración de las notificaciones de winsquad para avisarte cuando un agente te necesita. |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad) (8,891 estrellas) | TUI en Go que gestiona sesiones de Claude Code, Codex, OpenCode y Amp en worktrees | mediante WSL | Requiere tmux (según su README). |
| [psmux/psmux](https://github.com/psmux/psmux) (3,917 estrellas) | tmux para PowerShell y Windows Terminal, escrito en Rust | sí | Un multiplexor de terminal, no un gestor de agentes. |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd) (2,400 estrellas) | Cliente GUI nativo para el demonio de Herdr: sesiones, worktrees, actividad de los agentes | sí | Una aplicación de escritorio con su propio demonio. |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal) (2,287 estrellas) | Un fork de Windows Terminal con integración nativa de agentes | sí | Reemplaza tu terminal. winsquad controla el Windows Terminal que ya tienes. |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (467 estrellas), [mkurman/cmux-windows](https://github.com/mkurman/cmux-windows) (279 estrellas) | Espacios de trabajo / terminales de agentes para Windows | sí | Aplicaciones nuevas que hay que instalar. |

**El enfoque de winsquad:** no hay una terminal, aplicación ni demonio nuevos. Son unos pocos archivos de PowerShell que controlan el Windows Terminal, git y los CLI de agentes que ya tienes, más un archivo de configuración que puedes commitear para que tu equipo tenga el mismo escuadrón.

## Preguntas frecuentes

**¿winsquad envía datos a algún sitio?** No. No hace llamadas de red ni tiene telemetría. Tus agentes hablan con sus proveedores como de costumbre.

**¿Qué cambia en mi máquina?** Crea worktrees en `<repo>.winsquad\`, estado en `.git\winsquad\`, un bloque marcado en `.git\info\exclude`, archivos de hooks en los worktrees y una clave del registro para el nombre de la aplicación de las notificaciones. `winsquad clean` y `winsquad uninstall` los eliminan. [SECURITY.md](SECURITY.md) lo enumera todo.

**¿Es seguro ejecutar el `winsquad.json` de otra persona?** Solo si confías en él. Como un script, decide qué comandos se ejecutan en cada panel.

**¿Aprueba los avisos de permisos de mis agentes?** No. winsquad te avisa de que un agente está esperando. Aprobar depende de ti, en el panel del propio agente.

**No me llegó ninguna notificación.** Ejecuta `winsquad notify --test`. Después revisa Configuración de Windows > Sistema > Notificaciones y Asistente de concentración. Las notificaciones necesitan Windows PowerShell 5.1, que tienen todos los Windows 10 y 11.

**¿Por qué no puedo hacer clic en la notificación para saltar al panel?** Aún no está implementado. La notificación indica qué tarea te necesita, y el título del panel y el color de la pestaña coinciden con ella.

**¿Cómo se probó?** La CI ejecuta el conjunto de pruebas en Windows PowerShell 5.1, PowerShell 7 en Windows y PowerShell 7 en Ubuntu.
- **Cuadrículas de Windows Terminal:** la máquina de compilación no tiene Windows Terminal. Las cuadrículas se prueban comprobando el argv exacto que recibe un `wt.exe` simulado.
- **La alternativa** (una ventana por tarea) y **las notificaciones** se ejecutaron de verdad en Windows 10.
- **Los hooks de los agentes** siguen la documentación actual de cada agente, enlazada en la tabla anterior.

**¿Es este el backend de Windows Terminal que pide [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384)?** No. Esa incidencia pide que los equipos de agentes del propio Claude Code usen paneles de Windows Terminal. winsquad es un lanzador independiente que funciona con cualquier CLI de agente.

**¿Linux y macOS?** Funcionan mediante tmux, y las notificaciones mediante `notify-send` donde exista. Se prueban menos que Windows, que es para lo que sirve winsquad.

## Contribuir

Las incidencias y los pull requests son bienvenidos. Consulta [CONTRIBUTING.md](CONTRIBUTING.md). Las reglas más importantes:
- mantén todos los archivos `.ps1` en ASCII;
- mantén la sintaxis de Windows PowerShell 5.1;
- comprueba los flags de los agentes con la documentación del agente.

Ejecuta las pruebas con:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## Licencia

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Créditos

- [cmux](https://github.com/manaflow-ai/cmux) mostró lo importantes que son las notificaciones de los agentes. winsquad no comparte código con él.
- [claude-squad](https://github.com/smtg-ai/claude-squad) popularizó un worktree por agente.
- La línea de comandos de [Windows Terminal](https://github.com/microsoft/terminal) (`wt.exe`) hace posibles los paneles.
- Los formatos de los hooks provienen de la documentación de [Claude Code](https://code.claude.com/docs/en/hooks), [Codex CLI](https://github.com/openai/codex), [Gemini CLI](https://geminicli.com/docs/hooks/), [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) y [aider](https://aider.chat/docs/usage/notifications.html).
