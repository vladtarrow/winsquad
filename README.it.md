[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | **Italiano** | [Português](README.pt-BR.md)

# winsquad

**Esegui una squadra di agenti di coding nei pannelli di Windows Terminal, ciascuno nel proprio git worktree, con un toast quando uno ha bisogno di te.** Per gli sviluppatori Windows che usano Claude Code, Codex CLI, Gemini CLI, Copilot CLI o aider fianco a fianco. Non c'è nulla da installare: è un modulo PowerShell 5.1, e Windows ha già PowerShell.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![winsquad up e winsquad status in Windows PowerShell, e il toast mostrato da Windows](docs/demo.svg)

*Output reale di un'esecuzione su Windows 10 con l'agente demo incluso ([`examples/demo-agent.ps1`](examples/demo-agent.ps1)) al posto di una vera CLI di agente. Il testo del toast è quello che Windows ha salvato nella cronologia delle notifiche. Su quella macchina non c'era Windows Terminal, quindi winsquad ha aperto una finestra PowerShell per ogni task.*

## Avvio rapido

Windows (PowerShell):

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux (servono `pwsh` 7 e `tmux`):

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` scrive un `winsquad.json` con due task di esempio. Modifica i task prima di eseguire `winsquad up`. `winsquad install` aggiunge winsquad al tuo PATH in modo permanente e `winsquad doctor` controlla la tua configurazione.

Non hai ancora installato nessuna CLI di agente? Usa `"agent": "demo"` per provare l'intero flusso, toast inclusi.

## Funzionalità

- **Un worktree per agente.** Ogni task ottiene un proprio branch (`squad/<task>`) e un proprio git worktree in una cartella affiancata (`<repo>.winsquad\<task>`), così gli agenti non modificano mai la stessa copia di lavoro.
- **Una griglia di Windows Terminal.** `winsquad up` apre un pannello per task tramite `wt.exe` (`new-tab`, `split-pane`, `--title`, `-d`).
  - Fino a 4 pannelli per scheda (2x2); i task in più vanno in nuove schede; `--layout tabs` dà una scheda per task.
  - Ogni pannello riceve il titolo e il colore della scheda del proprio task.
- **Toast quando un agente ha bisogno di te.** "api - claude is waiting for you", quando chiede un permesso o termina il suo turno, e quando un agente esce. Usano l'interoperabilità WinRT integrata in Windows PowerShell 5.1, quindi non c'è alcun modulo da installare.
- **Hook configurati per te.** winsquad configura Claude Code, Codex CLI, Gemini CLI, Copilot CLI e aider. Non modifica mai un file tracciato da git, e `winsquad clean` rimuove tutto ciò che ha aggiunto.
- **I prompt arrivano esattamente come scritti.** Windows PowerShell 5.1 perde le virgolette incorporate quando avvia un programma. winsquad aggira il problema, quindi virgolette, backslash, a capo e testo non ASCII arrivano all'agente intatti. I test lo verificano con un vero programma nativo.
- **Stato a colpo d'occhio.** `winsquad status` mostra lo stato di ogni task (`working`, `needs you`, `your turn`, `exited`, `stopped`), i commit, i file modificati e l'ultima attività. `--watch` lo aggiorna di continuo e `--json` lo rende utilizzabile negli script.
- **Revisiona e integra.** `winsquad diff [task]` e `winsquad merge <task>` (`--commit` per il lavoro che l'agente ha lasciato non committato, `--squash` per un solo commit) servono a revisionare e integrare il lavoro. Poi `winsquad down` ferma gli agenti e `winsquad clean` rimuove i worktree.
- **I segreti restano fuori da git.** `"copy": [".env"]` copia i file locali in ogni worktree e li esclude da git lì, così né un agente né `merge --commit` possono committarli.
- **Funziona anche dove manca Windows Terminal.** Ottieni una finestra PowerShell per task. Su Linux e macOS, winsquad usa tmux.
- **Funziona con la execution policy predefinita "Restricted".** `bin\winsquad.cmd` avvia PowerShell con `-ExecutionPolicy Bypass` solo per quel processo.

## Agenti

| Agente | Si avvia come | Notifiche configurate da winsquad |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | hook `Notification` e `Stop` in `.claude/settings.local.json` |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`, passato con `-c` solo per questa esecuzione (Codex ignora `notify` nella configurazione di progetto) |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | hook `Notification` e `AfterAgent` in `.gemini/settings.json` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | hook `notification` e `agentStop` in `.github/hooks/winsquad.json` |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>` (una sola esecuzione) | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | solo toast di uscita: la documentazione di Cursor non conferma che il suo hook `stop` venga eseguito nella CLI |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode` (il prompt resta in `.winsquad/prompt.md`) | solo toast di uscita: non è stato possibile verificare i nomi degli eventi dei plugin |
| `shell` | un prompt PowerShell nel worktree | nessuna |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | chiama `winsquad notify` da sé |

Funziona anche qualsiasi altro agente: imposta `"agent"` su una riga di comando, oppure definisci un tuo agente sotto `"agents"`.

## Configurazione

`winsquad.json` si trova nella radice del repository. È JSON con commenti `//` consentiti, e [uno schema JSON](schema/winsquad.schema.json) offre il completamento nel tuo editor.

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

| Chiave | Cosa fa |
|---|---|
| `tasks[].name` | Nome del task: lettere, cifre, `.`, `_`, `-`. |
| `tasks[].agent` | Un agente integrato (tabella sopra), uno dei tuoi `agents` o una riga di comando. |
| `tasks[].prompt`, `tasks[].promptFile` | Prompt iniziale, come testo o come file. winsquad lo scrive anche in `.winsquad/prompt.md` nel worktree. |
| `tasks[].branch` | Predefinito `squad/<name>` (vedi `branchPrefix`). |
| `tasks[].args`, `tasks[].env`, `tasks[].color` | Argomenti aggiuntivi dell'agente, variabili d'ambiente e colore della scheda. |
| `base` | Da dove partono i branch dei task. Predefinito: il branch di cui è stato fatto il checkout nel worktree principale. |
| `worktreeRoot` | Predefinito: la cartella affiancata `<repo>.winsquad`. |
| `copy` | File non tracciati da copiare in ogni worktree, esclusi da git lì. |
| `layout`, `panesPerTab` | `grid` (predefinito, 4 pannelli per scheda) oppure `tabs`. |
| `terminal` | `auto` (predefinito), `wt`, `windows` (una finestra per task) oppure `tmux`. |
| `notify` | `false` disattiva i toast, oppure `{ "events": ["waiting", "done", "exit"] }`. |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`. `promptArgs` usa `{prompt}` e `{promptFile}`. |

Tutti i comandi: `init`, `up`, `status`, `diff`, `merge`, `down`, `clean`, `doctor`, `notify`, `install`, `uninstall`. Esegui `winsquad help <command>` per le opzioni di un singolo comando.

## Come funziona

1. **`winsquad up`** legge `winsquad.json` e crea o riutilizza un worktree per task con `git worktree add`. Poi scrive il file degli hook per l'agente del task e una specifica di avvio sotto `.git\winsquad\`.
2. **Apre i pannelli.**
   - Con Windows Terminal, avvia un unico comando `wt.exe`. Per quattro task i sotto-comandi sono:
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - Senza di esso, winsquad apre una finestra `powershell.exe` per task.
   - `winsquad up --dry-run` stampa il comando esatto e non modifica nulla.
3. **Ogni pannello esegue `src\pane.ps1`.** Imposta `WINSQUAD_TASK` e l'ambiente del task, poi avvia l'agente con il prompt come argomento unico.
4. **L'hook dell'agente chiama `winsquad notify`.** Questo registra l'evento per `winsquad status` e mostra un toast tramite `Windows.UI.Notifications`. L'app id del toast, `winsquad`, viene registrato una sola volta in `HKCU\Software\Classes\AppUserModelId`. L'hook non stampa nulla e termina sempre con 0, quindi non può mai bloccare né confondere l'agente.
5. **`winsquad down`** ferma l'albero dei processi di ogni agente. Lo script del pannello esce quindi con 0, così Windows Terminal chiude il pannello.

## Confronto con

Numero di stelle al 2026-11-30.

| Progetto | Cos'è | Windows | Note |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) (29,015 stars) | Terminale basato su Ghostty con schede verticali e notifiche per gli agenti di coding AI | no (solo macOS) | L'ispirazione per i toast "avvisami quando un agente ha bisogno di me" di winsquad. |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad) (8,891 stars) | TUI in Go che gestisce sessioni di Claude Code, Codex, OpenCode e Amp nei worktree | tramite WSL | Richiede tmux (secondo il suo README). |
| [psmux/psmux](https://github.com/psmux/psmux) (3,917 stars) | tmux per PowerShell e Windows Terminal, scritto in Rust | sì | Un multiplexer di terminale, non un gestore di agenti. |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd) (2,400 stars) | Client GUI nativo per il demone Herdr: sessioni, worktree, attività degli agenti | sì | Un'app desktop con un proprio demone. |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal) (2,287 stars) | Un fork di Windows Terminal con integrazione nativa degli agenti | sì | Sostituisce il tuo terminale. winsquad pilota il Windows Terminal che hai già. |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (467 stars), [mkurman/cmux-windows](https://github.com/mkurman/cmux-windows) (279 stars) | Workspace / terminali per agenti su Windows | sì | Nuove app da installare. |

**Il punto di vista di winsquad:** nessun nuovo terminale, app o demone. Sono pochi file PowerShell che pilotano il Windows Terminal, git e le CLI degli agenti che hai già, più un file di configurazione che puoi committare, così il tuo team ottiene la stessa squadra.

## FAQ

**winsquad invia dati da qualche parte?** No. Non fa chiamate di rete e non ha telemetria. I tuoi agenti parlano con i loro provider come al solito.

**Cosa modifica sulla mia macchina?** Crea worktree in `<repo>.winsquad\`, lo stato in `.git\winsquad\`, un blocco contrassegnato in `.git\info\exclude`, file di hook nei worktree e una chiave di registro per il nome dell'app dei toast. `winsquad clean` e `winsquad uninstall` li rimuovono. [SECURITY.md](SECURITY.md) elenca tutto.

**È sicuro eseguire il `winsquad.json` di qualcun altro?** Solo se ti fidi. Come uno script, decide quali comandi vengono eseguiti in ogni pannello.

**Approva le richieste di permesso dei miei agenti?** No. winsquad ti avvisa che un agente è in attesa. Approvare spetta a te, nel pannello dell'agente stesso.

**Non ho ricevuto nessun toast.** Esegui `winsquad notify --test`. Poi controlla Impostazioni di Windows > Sistema > Notifiche e Assistente alla concentrazione. I toast richiedono Windows PowerShell 5.1, presente in ogni Windows 10 e 11.

**Perché non posso cliccare sul toast per saltare al pannello?** Non è ancora stato realizzato. Il toast dice quale task ha bisogno di te, e il titolo del pannello e il colore della scheda corrispondono.

**Come è stato testato?** La CI esegue la suite di test su Windows PowerShell 5.1, PowerShell 7 su Windows e PowerShell 7 su Ubuntu.
- **Griglie di Windows Terminal:** la macchina di build non ha Windows Terminal. Le griglie sono testate verificando l'argv esatto che riceve un `wt.exe` sostitutivo.
- **Il ripiego** (una finestra per task) e **i toast** sono stati eseguiti davvero su Windows 10.
- **Gli hook degli agenti** seguono la documentazione attuale di ciascun agente, collegata nella tabella sopra.

**È il backend per Windows Terminal richiesto da [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384)?** No. Quella issue chiede che i team di agenti di Claude Code usino i pannelli di Windows Terminal. winsquad è un launcher separato che funziona con qualsiasi CLI di agente.

**Linux e macOS?** Funzionano tramite tmux, e le notifiche tramite `notify-send` dove esiste. Ricevono meno test di Windows, che è lo scopo di winsquad.

## Contribuire

Issue e pull request sono benvenute. Vedi [CONTRIBUTING.md](CONTRIBUTING.md). Le regole più importanti:
- mantieni ogni file `.ps1` in ASCII;
- mantieni la sintassi di Windows PowerShell 5.1;
- verifica i flag degli agenti con la documentazione dell'agente.

Esegui i test con:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## Licenza

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Crediti

- [cmux](https://github.com/manaflow-ai/cmux) ha mostrato quanto contino le notifiche degli agenti. winsquad non condivide codice con esso.
- [claude-squad](https://github.com/smtg-ai/claude-squad) ha reso popolare un worktree per agente.
- La riga di comando di [Windows Terminal](https://github.com/microsoft/terminal) (`wt.exe`) rende possibili i pannelli.
- I formati degli hook provengono dalla documentazione di [Claude Code](https://code.claude.com/docs/en/hooks), [Codex CLI](https://github.com/openai/codex), [Gemini CLI](https://geminicli.com/docs/hooks/), [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) e [aider](https://aider.chat/docs/usage/notifications.html).
