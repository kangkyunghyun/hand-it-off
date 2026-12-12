# Install

## Recommended: clone and run install.sh

```bash
git clone https://github.com/kangkyunghyun/hio ~/.hio && ~/.hio/install.sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

`install.sh` links the `hio` command into `~/.local/bin` and the skill into the skill folder of every coding agent it finds on your Mac ([support.md](support.md) lists the folders). `~/.local/bin` is not on the default macOS PATH, hence the second line. The installer only creates symlinks, never overwrites a file, folder, or link that is already there (it reports it and exits 1), and does not use the network.

| Option | Meaning |
|---|---|
| `--claude-only`, `--codex-only`, `--gemini-only`, `--agy-only`, `--grok-only`, `--copilot-only` | link only for these agents (combinable; also without `-only`) |
| `--all` | every agent in the table, found or not |
| `--dry-run` | show what would happen, change nothing |
| `--no-bin` | do not link the command |
| `--bin <dir>` | link the command into another folder (an absolute path) |

`~/.hio/update.sh` fast-forwards the checkout (`--check` only reports whether an update is available; exit 1 if there is one). Installed links point into the checkout, so nothing else changes. `~/.hio/uninstall.sh` removes only the links that point into this checkout. All three scripts call `hio install-skill` and `hio update`.

## Other ways to install the skill

These install only the skill. The `hio` command is still needed, so run the recommended lines first.

Claude Code plugin ([plugin marketplaces](https://code.claude.com/docs/en/plugins/create-marketplace)):

```text
/plugin marketplace add kangkyunghyun/hio
/plugin install hio@hio
```

[skills CLI](https://github.com/vercel-labs/skills), which copies the skill folder to the agents you pick:

```bash
npx skills add kangkyunghyun/hio -g -a claude-code -a codex
```

Gemini CLI extension ([extensions](https://geminicli.com/docs/extensions/reference/)). Gemini CLI's docs say that for unpaid and Google One users it was replaced by Antigravity CLI on June 18, 2026 ([banner](https://geminicli.com/docs/extensions/)).

```bash
gemini extensions install https://github.com/kangkyunghyun/hio
```

Agents without skills: paste [snippets/AGENTS.md](snippets/AGENTS.md) into your `AGENTS.md`, `GEMINI.md`, or other instruction file.

## First run

Run `hio check --app duet`. It checks everything the app needs and lists, in order, only the steps that are still missing (exit 6). Every command that sends or reads runs the same check first and sends nothing until it passes. See [cli.md](cli.md).
