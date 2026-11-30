[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | **Deutsch** | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# winsquad

**Starte ein Team aus Coding-Agenten in Windows-Terminal-Panes, jeden in einem eigenen git worktree, und bekomme einen Toast, sobald einer dich braucht.** Für Windows-Entwickler, die Claude Code, Codex CLI, Gemini CLI, Copilot CLI oder aider nebeneinander einsetzen. Nichts zu installieren: Es ist ein PowerShell-5.1-Modul, und PowerShell ist in Windows schon enthalten.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![winsquad up und winsquad status in Windows PowerShell sowie der Toast, den Windows angezeigt hat](docs/demo.svg)

*Echte Ausgabe eines Laufs unter Windows 10, mit dem mitgelieferten Demo-Agenten ([`examples/demo-agent.ps1`](examples/demo-agent.ps1)) statt einer echten Agent-CLI. Der Toast-Text ist der, den Windows in seinem Benachrichtigungsverlauf gespeichert hat. Auf diesem Rechner war kein Windows Terminal installiert, deshalb hat winsquad pro Task ein eigenes PowerShell-Fenster geöffnet.*

## Schnellstart

Windows (PowerShell):

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux (benötigt `pwsh` 7 und `tmux`):

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` schreibt eine `winsquad.json` mit zwei Beispiel-Tasks. Passe die Tasks an, bevor du `winsquad up` ausführst. `winsquad install` trägt winsquad dauerhaft in deinen PATH ein, und `winsquad doctor` prüft deine Einrichtung.

Noch keine Agent-CLI installiert? Nimm `"agent": "demo"`, um den ganzen Ablauf auszuprobieren, Toasts inklusive.

## Funktionen

- **Ein worktree pro Agent.** Jeder Task bekommt einen eigenen Branch (`squad/<task>`) und einen eigenen git worktree in einem Nachbarordner (`<repo>.winsquad\<task>`), sodass Agenten nie im selben Checkout arbeiten.
- **Ein Windows-Terminal-Raster.** `winsquad up` öffnet pro Task eine Pane über `wt.exe` (`new-tab`, `split-pane`, `--title`, `-d`).
  - Bis zu 4 Panes pro Tab (2x2), weitere Tasks landen in neuen Tabs; mit `--layout tabs` gibt es einen Tab pro Task.
  - Jede Pane erhält den Titel und die Tab-Farbe ihres Tasks.
- **Toasts, wenn ein Agent dich braucht.** „api - claude is waiting for you“, wenn er um eine Berechtigung bittet oder seinen Zug beendet, und wenn ein Agent sich beendet. Sie nutzen das in Windows PowerShell 5.1 eingebaute WinRT-Interop, es ist also kein Modul zu installieren.
- **Hooks werden für dich eingerichtet.** winsquad bindet Claude Code, Codex CLI, Gemini CLI, Copilot CLI und aider an. Es ändert nie eine Datei, die git verfolgt, und `winsquad clean` entfernt alles, was es hinzugefügt hat.
- **Prompts kommen genau so an, wie sie geschrieben wurden.** Windows PowerShell 5.1 verliert eingebettete Anführungszeichen, wenn es ein Programm startet. winsquad umgeht das, sodass Anführungszeichen, Backslashes, Zeilenumbrüche und Nicht-ASCII-Text unverändert beim Agenten ankommen. Tests prüfen das mit einem echten nativen Programm.
- **Status auf einen Blick.** `winsquad status` zeigt für jeden Task den Zustand (`working`, `needs you`, `your turn`, `exited`, `stopped`), Commits, geänderte Dateien und die letzte Aktivität. `--watch` aktualisiert die Anzeige laufend, `--json` macht sie skriptbar.
- **Prüfen und übernehmen.** `winsquad diff [task]` und `winsquad merge <task>` (`--commit` für Arbeit, die der Agent uncommittet gelassen hat, `--squash` für einen einzelnen Commit) dienen zum Prüfen und Übernehmen der Arbeit. Danach beendet `winsquad down` die Agenten und `winsquad clean` entfernt die worktrees.
- **Geheimnisse bleiben aus git heraus.** `"copy": [".env"]` kopiert lokale Dateien in jeden worktree und schließt sie dort per git-exclude aus, sodass weder ein Agent noch `merge --commit` sie committen kann.
- **Funktioniert auch ohne Windows Terminal.** Du bekommst dann pro Task ein PowerShell-Fenster. Unter Linux und macOS verwendet winsquad tmux.
- **Funktioniert mit der Standard-Ausführungsrichtlinie „Restricted“.** `bin\winsquad.cmd` startet PowerShell mit `-ExecutionPolicy Bypass`, und zwar nur für diesen Prozess.

## Agenten

| Agent | Startet als | Benachrichtigungen, die winsquad einrichtet |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | `Notification`- und `Stop`-Hooks in `.claude/settings.local.json` |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`, nur für diesen Lauf mit `-c` übergeben (Codex ignoriert `notify` in der Projektkonfiguration) |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | `Notification`- und `AfterAgent`-Hooks in `.gemini/settings.json` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | `notification`- und `agentStop`-Hooks in `.github/hooks/winsquad.json` |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>` (einmalig) | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | nur Toast beim Beenden: Die Cursor-Dokumentation bestätigt nicht, dass sein `stop`-Hook in der CLI läuft |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode` (der Prompt bleibt in `.winsquad/prompt.md`) | nur Toast beim Beenden: Die Event-Namen der Plugins ließen sich nicht verifizieren |
| `shell` | ein PowerShell-Prompt im worktree | keine |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | ruft `winsquad notify` selbst auf |

Alles andere funktioniert ebenfalls: Setze `"agent"` auf eine Befehlszeile oder definiere unter `"agents"` deinen eigenen Agenten.

## Konfiguration

`winsquad.json` liegt im Wurzelverzeichnis des Repositorys. Es ist JSON, in dem `//`-Kommentare erlaubt sind, und [ein JSON-Schema](schema/winsquad.schema.json) liefert deinem Editor die Autovervollständigung.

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

| Schlüssel | Was er bewirkt |
|---|---|
| `tasks[].name` | Name des Tasks: Buchstaben, Ziffern, `.`, `_`, `-`. |
| `tasks[].agent` | Ein eingebauter Agent (Tabelle oben), einer deiner `agents` oder eine Befehlszeile. |
| `tasks[].prompt`, `tasks[].promptFile` | Start-Prompt, als Text oder als Datei. winsquad schreibt ihn außerdem nach `.winsquad/prompt.md` im worktree. |
| `tasks[].branch` | Standard `squad/<name>` (siehe `branchPrefix`). |
| `tasks[].args`, `tasks[].env`, `tasks[].color` | Zusätzliche Agent-Argumente, Umgebungsvariablen und Tab-Farbe. |
| `base` | Wo die Task-Branches beginnen. Standard: der Branch, der im Haupt-worktree ausgecheckt ist. |
| `worktreeRoot` | Standard: der Nachbarordner `<repo>.winsquad`. |
| `copy` | Nicht verfolgte Dateien, die in jeden worktree kopiert und dort per git-exclude ausgeschlossen werden. |
| `layout`, `panesPerTab` | `grid` (Standard, 4 Panes pro Tab) oder `tabs`. |
| `terminal` | `auto` (Standard), `wt`, `windows` (ein Fenster pro Task) oder `tmux`. |
| `notify` | `false` schaltet Toasts aus, oder `{ "events": ["waiting", "done", "exit"] }`. |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`. `promptArgs` verwendet `{prompt}` und `{promptFile}`. |

Alle Befehle: `init`, `up`, `status`, `diff`, `merge`, `down`, `clean`, `doctor`, `notify`, `install`, `uninstall`. Mit `winsquad help <command>` siehst du die Optionen eines einzelnen Befehls.

## So funktioniert es

1. **`winsquad up`** liest `winsquad.json` und legt pro Task mit `git worktree add` einen worktree an oder verwendet einen vorhandenen weiter. Danach schreibt es die Hook-Datei für den Agenten des Tasks und eine Startspezifikation unter `.git\winsquad\`.
2. **Es öffnet die Panes.**
   - Mit Windows Terminal startet es einen einzelnen `wt.exe`-Befehl. Bei vier Tasks lauten die Unterbefehle:
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - Ohne Windows Terminal öffnet winsquad pro Task ein `powershell.exe`-Fenster.
   - `winsquad up --dry-run` gibt den genauen Befehl aus und ändert nichts.
3. **Jede Pane führt `src\pane.ps1` aus.** Das Skript setzt `WINSQUAD_TASK` und die Umgebung des Tasks und startet dann den Agenten mit dem Prompt als einzelnem Argument.
4. **Der Hook des Agenten ruft `winsquad notify` auf.** Das hält das Ereignis für `winsquad status` fest und zeigt über `Windows.UI.Notifications` einen Toast an. Die App-ID des Toasts, `winsquad`, wird einmalig unter `HKCU\Software\Classes\AppUserModelId` registriert. Der Hook gibt nichts aus und beendet sich immer mit 0, kann den Agenten also weder blockieren noch verwirren.
5. **`winsquad down`** beendet den Prozessbaum jedes Agenten. Das Pane-Skript endet danach mit 0, sodass Windows Terminal die Pane schließt.

## Im Vergleich

Sternezahlen Stand 2026-11-30.

| Projekt | Was es ist | Windows | Anmerkungen |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) (29,015 stars) | Ghostty-basiertes Terminal mit vertikalen Tabs und Benachrichtigungen für KI-Coding-Agenten | nein (nur macOS) | Die Inspiration für die „Sag mir Bescheid, wenn ein Agent mich braucht“-Toasts von winsquad. |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad) (8,891 stars) | Go-TUI, die Sitzungen von Claude Code, Codex, OpenCode und Amp in worktrees verwaltet | über WSL | Benötigt tmux (laut README). |
| [psmux/psmux](https://github.com/psmux/psmux) (3,917 stars) | tmux für PowerShell und Windows Terminal, in Rust geschrieben | ja | Ein Terminal-Multiplexer, kein Agenten-Manager. |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd) (2,400 stars) | Native GUI-Anwendung für den Herdr-Daemon: Sitzungen, worktrees, Agentenaktivität | ja | Eine Desktop-App mit eigenem Daemon. |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal) (2,287 stars) | Ein Fork von Windows Terminal mit nativer Agentenintegration | ja | Ersetzt dein Terminal. winsquad steuert das Windows Terminal, das du schon hast. |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (467 stars), [mkurman/cmux-windows](https://github.com/mkurman/cmux-windows) (279 stars) | Agenten-Workspaces / Terminals für Windows | ja | Neue Apps, die man installieren muss. |

**Der Ansatz von winsquad:** Es gibt kein neues Terminal, keine neue App und keinen neuen Daemon. Es sind ein paar PowerShell-Dateien, die das Windows Terminal, git und die Agent-CLIs steuern, die du schon hast, dazu eine Konfigurationsdatei, die du committen kannst, damit dein Team dasselbe Squad bekommt.

## FAQ

**Sendet winsquad Daten irgendwohin?** Nein. Es macht keine Netzwerkaufrufe und hat keine Telemetrie. Deine Agenten sprechen wie gewohnt mit ihren Anbietern.

**Was ändert es auf meinem Rechner?** Es legt worktrees in `<repo>.winsquad\` an, Zustandsdaten in `.git\winsquad\`, einen markierten Block in `.git\info\exclude`, Hook-Dateien in den worktrees und einen Registry-Schlüssel für den Toast-App-Namen. `winsquad clean` und `winsquad uninstall` entfernen sie. [SECURITY.md](SECURITY.md) listet alles auf.

**Ist es sicher, die `winsquad.json` von jemand anderem auszuführen?** Nur, wenn du ihr vertraust. Wie ein Skript legt sie fest, welche Befehle in jeder Pane laufen.

**Bestätigt es Berechtigungsabfragen für meine Agenten?** Nein. winsquad sagt dir, dass ein Agent wartet. Das Bestätigen liegt bei dir, in der Pane des Agenten.

**Ich habe keinen Toast bekommen.** Führe `winsquad notify --test` aus. Prüfe dann in den Windows-Einstellungen unter System > Benachrichtigungen und den Fokus-Assistenten. Toasts benötigen Windows PowerShell 5.1, das jedes Windows 10 und 11 hat.

**Warum kann ich nicht auf den Toast klicken, um zur Pane zu springen?** Das ist noch nicht gebaut. Der Toast sagt, welcher Task dich braucht, und Pane-Titel und Tab-Farbe passen dazu.

**Wie wurde das getestet?** CI führt die Testsuite auf Windows PowerShell 5.1, PowerShell 7 unter Windows und PowerShell 7 unter Ubuntu aus.
- **Windows-Terminal-Raster:** Der Build-Rechner hat kein Windows Terminal. Die Raster werden getestet, indem das genaue argv geprüft wird, das ein Stellvertreter-`wt.exe` erhält.
- **Der Fallback** (ein Fenster pro Task) und **Toasts** wurden unter Windows 10 echt ausgeführt.
- **Agent-Hooks** folgen der jeweils aktuellen Dokumentation des Agenten, verlinkt in der Tabelle oben.

**Ist das das Windows-Terminal-Backend, um das [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384) bittet?** Nein. Dieses Issue verlangt, dass die eigenen Agent-Teams von Claude Code Windows-Terminal-Panes nutzen. winsquad ist ein eigenständiger Launcher, der mit jeder Agent-CLI funktioniert.

**Linux und macOS?** Sie funktionieren über tmux, Benachrichtigungen über `notify-send`, wo es vorhanden ist. Sie werden weniger getestet als Windows, für das winsquad gedacht ist.

## Mitwirken

Issues und Pull Requests sind willkommen. Siehe [CONTRIBUTING.md](CONTRIBUTING.md). Die wichtigsten Regeln:
- Halte jede `.ps1`-Datei ASCII-only;
- bleibe bei der Syntax von Windows PowerShell 5.1;
- prüfe Agent-Flags anhand der Dokumentation des Agenten.

Die Tests laufen so:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## Lizenz

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Danksagung

- [cmux](https://github.com/manaflow-ai/cmux) hat gezeigt, wie wichtig Agenten-Benachrichtigungen sind. winsquad teilt keinen Code damit.
- [claude-squad](https://github.com/smtg-ai/claude-squad) hat einen worktree pro Agent populär gemacht.
- Die Befehlszeile von [Windows Terminal](https://github.com/microsoft/terminal) (`wt.exe`) macht die Panes möglich.
- Die Hook-Formate stammen aus der Dokumentation von [Claude Code](https://code.claude.com/docs/en/hooks), [Codex CLI](https://github.com/openai/codex), [Gemini CLI](https://geminicli.com/docs/hooks/), [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) und [aider](https://aider.chat/docs/usage/notifications.html).
