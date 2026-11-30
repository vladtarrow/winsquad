[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | **Français** | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# winsquad

**Lancez une escouade d'agents de code dans des volets Windows Terminal, chacun dans son propre worktree git, avec une notification toast quand l'un d'eux a besoin de vous.** Pour les développeurs Windows qui font tourner Claude Code, Codex CLI, Gemini CLI, Copilot CLI ou aider côte à côte. Rien à installer : c'est un module PowerShell 5.1, et Windows a déjà PowerShell.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/winsquad/actions/workflows/ci.yml)

![winsquad up et winsquad status dans Windows PowerShell, et le toast affiché par Windows](docs/demo.svg)

*Sortie réelle d'une exécution sous Windows 10, avec l'agent de démonstration fourni ([`examples/demo-agent.ps1`](examples/demo-agent.ps1)) à la place d'un vrai CLI d'agent. Le texte du toast est celui que Windows a conservé dans son historique de notifications. Cette machine n'avait pas Windows Terminal, donc winsquad a ouvert une fenêtre PowerShell par tâche.*

## Démarrage rapide

Windows (PowerShell) :

```powershell
git clone https://github.com/vladtarrow/winsquad "$HOME\winsquad"; Set-Alias winsquad "$HOME\winsquad\bin\winsquad.cmd"
cd C:\path\to\your\repo; winsquad init
winsquad up
```

macOS / Linux (nécessite `pwsh` 7 et `tmux`) :

```sh
git clone https://github.com/vladtarrow/winsquad ~/winsquad && alias winsquad=~/winsquad/bin/winsquad
cd ~/path/to/your/repo && winsquad init
winsquad up
```

`winsquad init` écrit un `winsquad.json` avec deux tâches d'exemple. Modifiez les tâches avant de lancer `winsquad up`. `winsquad install` ajoute winsquad à votre PATH de façon permanente, et `winsquad doctor` vérifie votre installation.

Pas encore de CLI d'agent installé ? Utilisez `"agent": "demo"` pour essayer tout le parcours, toasts compris.

## Fonctionnalités

- **Un worktree par agent.** Chaque tâche a sa propre branche (`squad/<task>`) et son propre worktree git dans un dossier voisin (`<repo>.winsquad\<task>`), si bien que les agents n'éditent jamais la même copie de travail.
- **Une grille Windows Terminal.** `winsquad up` ouvre un volet par tâche via `wt.exe` (`new-tab`, `split-pane`, `--title`, `-d`).
  - Jusqu'à 4 volets par onglet (2x2), les tâches suivantes vont dans de nouveaux onglets ; `--layout tabs` donne un onglet par tâche.
  - Chaque volet reçoit le titre et la couleur d'onglet de sa tâche.
- **Des toasts quand un agent a besoin de vous.** « api - claude is waiting for you », quand il demande une autorisation ou termine son tour, et quand un agent se termine. Ils utilisent l'interopérabilité WinRT intégrée à Windows PowerShell 5.1, donc aucun module à installer.
- **Hooks configurés pour vous.** winsquad branche Claude Code, Codex CLI, Gemini CLI, Copilot CLI et aider. Il ne modifie jamais un fichier suivi par git, et `winsquad clean` supprime tout ce qu'il a ajouté.
- **Les prompts arrivent exactement comme écrits.** Windows PowerShell 5.1 perd les guillemets imbriqués quand il lance un programme. winsquad contourne ce problème, si bien que guillemets, barres obliques inverses, sauts de ligne et texte non ASCII parviennent intacts à l'agent. Les tests le vérifient avec un vrai programme natif.
- **L'état en un coup d'œil.** `winsquad status` affiche l'état de chaque tâche (`working`, `needs you`, `your turn`, `exited`, `stopped`), les commits, les fichiers modifiés et la dernière activité. `--watch` le rafraîchit et `--json` permet de l'utiliser dans des scripts.
- **Relire et intégrer.** `winsquad diff [task]` et `winsquad merge <task>` (`--commit` pour le travail que l'agent a laissé non commité, `--squash` pour un seul commit) permettent de relire et d'intégrer le travail. Ensuite, `winsquad down` arrête les agents et `winsquad clean` supprime les worktrees.
- **Les secrets restent hors de git.** `"copy": [".env"]` copie des fichiers locaux dans chaque worktree et les exclut de git à cet endroit, si bien ni un agent ni `merge --commit` ne peuvent les commiter.
- **Fonctionne sans Windows Terminal.** Vous obtenez une fenêtre PowerShell par tâche. Sous Linux et macOS, winsquad utilise tmux.
- **Fonctionne avec la stratégie d'exécution par défaut « Restricted ».** `bin\winsquad.cmd` lance PowerShell avec `-ExecutionPolicy Bypass` pour ce seul processus.

## Agents

| Agent | Lancé comme | Notifications configurées par winsquad |
|---|---|---|
| [Claude Code](https://code.claude.com/docs/en/hooks) | `claude "<prompt>"` | Hooks `Notification` et `Stop` dans `.claude/settings.local.json` |
| [Codex CLI](https://github.com/openai/codex) | `codex "<prompt>"` | `notify`, passé avec `-c` pour cette exécution seulement (Codex ignore `notify` dans la configuration du projet) |
| [Gemini CLI](https://geminicli.com/docs/hooks/) | `gemini -i "<prompt>"` | Hooks `Notification` et `AfterAgent` dans `.gemini/settings.json` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) | `copilot -i "<prompt>"` | Hooks `notification` et `agentStop` dans `.github/hooks/winsquad.json` |
| [aider](https://aider.chat/docs/usage/notifications.html) | `aider --message-file <prompt file>` (une seule passe) | `--notifications-command` |
| [Cursor CLI](https://cursor.com/docs/cli/overview) | `agent "<prompt>"` | toast de sortie seulement : la documentation de Cursor ne confirme pas que son hook `stop` s'exécute dans le CLI |
| [OpenCode](https://opencode.ai/docs/cli/) | `opencode` (le prompt reste dans `.winsquad/prompt.md`) | toast de sortie seulement : les noms d'événements des plugins n'ont pas pu être vérifiés |
| `shell` | une invite PowerShell dans le worktree | aucune |
| `demo` | [`examples/demo-agent.ps1`](examples/demo-agent.ps1) | appelle `winsquad notify` lui-même |

Tout autre agent fonctionne aussi : donnez à `"agent"` une ligne de commande, ou définissez votre propre agent sous `"agents"`.

## Configuration

`winsquad.json` se trouve à la racine du dépôt. C'est du JSON où les commentaires `//` sont autorisés, et [un schéma JSON](schema/winsquad.schema.json) donne la complétion à votre éditeur.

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

| Clé | Rôle |
|---|---|
| `tasks[].name` | Nom de la tâche : lettres, chiffres, `.`, `_`, `-`. |
| `tasks[].agent` | Un agent intégré (tableau ci-dessus), l'un de vos `agents`, ou une ligne de commande. |
| `tasks[].prompt`, `tasks[].promptFile` | Prompt de départ, sous forme de texte ou de fichier. winsquad l'écrit aussi dans `.winsquad/prompt.md` dans le worktree. |
| `tasks[].branch` | Par défaut `squad/<name>` (voir `branchPrefix`). |
| `tasks[].args`, `tasks[].env`, `tasks[].color` | Arguments supplémentaires de l'agent, variables d'environnement et couleur d'onglet. |
| `base` | Point de départ des branches de tâche. Par défaut : la branche extraite dans le worktree principal. |
| `worktreeRoot` | Par défaut : le dossier voisin `<repo>.winsquad`. |
| `copy` | Fichiers non suivis à copier dans chaque worktree, exclus de git à cet endroit. |
| `layout`, `panesPerTab` | `grid` (par défaut, 4 volets par onglet) ou `tabs`. |
| `terminal` | `auto` (par défaut), `wt`, `windows` (une fenêtre par tâche) ou `tmux`. |
| `notify` | `false` désactive les toasts, ou `{ "events": ["waiting", "done", "exit"] }`. |
| `agents` | `{ "extends", "command", "args", "promptArgs", "hooks" }`. `promptArgs` utilise `{prompt}` et `{promptFile}`. |

Toutes les commandes : `init`, `up`, `status`, `diff`, `merge`, `down`, `clean`, `doctor`, `notify`, `install`, `uninstall`. Lancez `winsquad help <command>` pour connaître les options d'une commande.

## Fonctionnement

1. **`winsquad up`** lit `winsquad.json` et crée ou réutilise un worktree par tâche avec `git worktree add`. Il écrit ensuite le fichier de hooks de l'agent de la tâche et une spécification de lancement sous `.git\winsquad\`.
2. **Il ouvre les volets.**
   - Avec Windows Terminal, il lance une seule commande `wt.exe`. Pour quatre tâches, les sous-commandes sont :
     `new-tab` (api) `; split-pane -V -s 0.5` (tests) `; split-pane -H -s 0.5` (dev) `; move-focus left ; split-pane -H -s 0.5` (ui) `; move-focus first`
   - Sans Windows Terminal, winsquad ouvre une fenêtre `powershell.exe` par tâche.
   - `winsquad up --dry-run` affiche la commande exacte sans rien modifier.
3. **Chaque volet exécute `src\pane.ps1`.** Il définit `WINSQUAD_TASK` et l'environnement de la tâche, puis lance l'agent avec le prompt comme argument unique.
4. **Le hook de l'agent appelle `winsquad notify`.** Cela enregistre l'événement pour `winsquad status` et affiche un toast via `Windows.UI.Notifications`. L'identifiant d'application du toast, `winsquad`, est enregistré une seule fois sous `HKCU\Software\Classes\AppUserModelId`. Le hook n'affiche rien et se termine toujours avec le code 0, il ne peut donc jamais bloquer ni perturber l'agent.
5. **`winsquad down`** arrête l'arbre de processus de chaque agent. Le script du volet se termine alors avec le code 0, et Windows Terminal ferme le volet.

## Comparaison

Nombre d'étoiles au 2026-11-30.

| Projet | De quoi s'agit-il | Windows | Remarques |
|---|---|---|---|
| [manaflow-ai/cmux](https://github.com/manaflow-ai/cmux) (29,015 stars) | Terminal basé sur Ghostty, avec onglets verticaux et notifications, pour les agents de code IA | non (macOS uniquement) | L'inspiration des toasts « prévenez-moi quand un agent a besoin de moi » de winsquad. |
| [smtg-ai/claude-squad](https://github.com/smtg-ai/claude-squad) (8,891 stars) | TUI en Go qui gère des sessions Claude Code, Codex, OpenCode et Amp dans des worktrees | via WSL | Nécessite tmux (d'après son README). |
| [psmux/psmux](https://github.com/psmux/psmux) (3,917 stars) | tmux pour PowerShell et Windows Terminal, écrit en Rust | oui | Un multiplexeur de terminal, pas un gestionnaire d'agents. |
| [sheprd-labs/sheprd](https://github.com/sheprd-labs/sheprd) (2,400 stars) | Client graphique natif pour le démon Herdr : sessions, worktrees, activité des agents | oui | Une application de bureau avec son propre démon. |
| [microsoft/intelligent-terminal](https://github.com/microsoft/intelligent-terminal) (2,287 stars) | Un fork de Windows Terminal avec intégration native des agents | oui | Remplace votre terminal. winsquad pilote le Windows Terminal que vous avez déjà. |
| [openwong2kim/wmux](https://github.com/openwong2kim/wmux) (467 stars), [mkurman/cmux-windows](https://github.com/mkurman/cmux-windows) (279 stars) | Espaces de travail / terminaux d'agents pour Windows | oui | De nouvelles applications à installer. |

**L'approche de winsquad :** pas de nouveau terminal, de nouvelle application ni de démon. Ce sont quelques fichiers PowerShell qui pilotent le Windows Terminal, git et les CLI d'agents que vous avez déjà, plus un fichier de configuration que vous pouvez commiter pour que votre équipe obtienne la même escouade.

## FAQ

**winsquad envoie-t-il des données quelque part ?** Non. Il ne fait aucun appel réseau et n'a aucune télémétrie. Vos agents communiquent avec leurs fournisseurs comme d'habitude.

**Qu'est-ce qu'il modifie sur ma machine ?** Il crée des worktrees dans `<repo>.winsquad\`, un état dans `.git\winsquad\`, un bloc balisé dans `.git\info\exclude`, des fichiers de hooks dans les worktrees, et une clé de registre pour le nom d'application du toast. `winsquad clean` et `winsquad uninstall` les suppriment. [SECURITY.md](SECURITY.md) en donne la liste complète.

**Peut-on exécuter sans risque le `winsquad.json` de quelqu'un d'autre ?** Seulement si vous lui faites confiance. Comme un script, il décide quelles commandes s'exécutent dans chaque volet.

**Approuve-t-il les demandes d'autorisation de mes agents ?** Non. winsquad vous prévient qu'un agent attend. L'approbation vous revient, dans le volet de l'agent lui-même.

**Je n'ai reçu aucun toast.** Lancez `winsquad notify --test`. Vérifiez ensuite Paramètres Windows > Système > Notifications et Assistant de concentration. Les toasts nécessitent Windows PowerShell 5.1, présent sur tous les Windows 10 et 11.

**Pourquoi ne puis-je pas cliquer sur le toast pour aller au volet ?** Ce n'est pas encore développé. Le toast indique quelle tâche a besoin de vous, et le titre du volet et la couleur d'onglet y correspondent.

**Comment cela a-t-il été testé ?** La CI exécute la suite de tests sur Windows PowerShell 5.1, sur PowerShell 7 sous Windows et sur PowerShell 7 sous Ubuntu.
- **Grilles Windows Terminal :** la machine de build n'a pas Windows Terminal. Les grilles sont testées en vérifiant l'argv exact que reçoit un `wt.exe` factice.
- **Le mode de repli** (une fenêtre par tâche) et **les toasts** ont été exécutés pour de vrai sous Windows 10.
- **Les hooks des agents** suivent la documentation actuelle de chaque agent, liée dans le tableau ci-dessus.

**Est-ce le backend Windows Terminal que demande [claude-code#24384](https://github.com/anthropics/claude-code/issues/24384) ?** Non. Cette issue demande que les équipes d'agents de Claude Code utilisent elles-mêmes des volets Windows Terminal. winsquad est un lanceur distinct qui fonctionne avec n'importe quel CLI d'agent.

**Et Linux et macOS ?** Ils fonctionnent via tmux, et les notifications via `notify-send` lorsqu'il existe. Ils sont moins testés que Windows, qui est la raison d'être de winsquad.

## Contribuer

Les issues et les pull requests sont les bienvenues. Voir [CONTRIBUTING.md](CONTRIBUTING.md). Les règles les plus importantes :
- garder tous les fichiers `.ps1` en ASCII ;
- garder la syntaxe de Windows PowerShell 5.1 ;
- vérifier les options des agents dans la documentation de chaque agent.

Lancez les tests avec :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
```

## Licence

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Remerciements

- [cmux](https://github.com/manaflow-ai/cmux) a montré à quel point les notifications d'agents comptent. winsquad ne partage aucun code avec lui.
- [claude-squad](https://github.com/smtg-ai/claude-squad) a popularisé un worktree par agent.
- La ligne de commande de [Windows Terminal](https://github.com/microsoft/terminal) (`wt.exe`) rend les volets possibles.
- Les formats de hooks viennent de la documentation de [Claude Code](https://code.claude.com/docs/en/hooks), [Codex CLI](https://github.com/openai/codex), [Gemini CLI](https://geminicli.com/docs/hooks/), [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) et [aider](https://aider.chat/docs/usage/notifications.html).
