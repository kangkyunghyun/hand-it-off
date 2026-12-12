# Install

## Recommended: clone and run install.sh (command and skill)

```bash
git clone https://github.com/kangkyunghyun/hio ~/.hio && ~/.hio/install.sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

`install.sh` links the `hio` command into `~/.local/bin` and the skill into the skill folder of every coding agent it finds on your Mac ([support.md](support.md) lists the folders). `~/.local/bin` is not on the default macOS PATH, hence the second line. The installer only creates symlinks, never overwrites a file, folder, or link that is already there (it reports it and exits 1), and does not use the network. It also removes skill links left under the old name `hand-it-off` that point into this checkout; an old `hand-it-off` command link stays, because that name still runs `hio`.

| Option | Meaning |
|---|---|
| `--claude-only`, `--codex-only`, `--gemini-only`, `--agy-only`, `--grok-only`, `--copilot-only` | link only for these agents (combinable; also without `-only`) |
| `--all` | every agent in the table, found or not |
| `--dry-run` | show what would happen, change nothing |
| `--no-bin` | do not link the command |
| `--bin <dir>` | link the command into another folder (an absolute path) |

`~/.hio/update.sh` fast-forwards the checkout (`--check` only reports whether an update is available; exit 1 if there is one). Installed links point into the checkout, so nothing else changes. `~/.hio/uninstall.sh` removes only the links that point into this checkout. All three scripts call `hio install-skill` and `hio update`.

## Second way: npx skills, plus the command

[skills CLI](https://github.com/vercel-labs/skills) installs the skill from GitHub:

```bash
npx skills add kangkyunghyun/hio -g -a claude-code -a codex
```

Measured with skills CLI 1.10.1 on macOS in an empty `HOME`: it copied only `skills/hio/SKILL.md` to `~/.agents/skills/hio/` (the folder Codex reads), linked `~/.claude/skills/hio` to that folder for Claude Code, and recorded the install in `~/.agents/.skill-lock.json`. It did not install the `hio` command: no `bin/` or `adapters/` folder is copied, and nothing is added to PATH. Get the command with one line:

```bash
git clone https://github.com/kangkyunghyun/hio ~/.hio && mkdir -p ~/.local/bin && ln -s ~/.hio/bin/hio ~/.local/bin/hio
```

Add `~/.local/bin` to PATH as in the recommended way. Do not run `install.sh` on top of a skill installed with `npx skills`: it finds the copied skill folder and leaves it alone (it reports `skipped` and exits 1), so use the line above. There is no npm package for hio.

## Other ways to install the skill

These install only the skill. The `hio` command is still needed, so run the clone line above first.

Claude Code plugin ([plugin marketplaces](https://code.claude.com/docs/en/plugins/create-marketplace)):

```text
/plugin marketplace add kangkyunghyun/hio
/plugin install hio@hio
```

Gemini CLI extension ([extensions](https://geminicli.com/docs/extensions/reference/)). Gemini CLI's docs say that for unpaid and Google One users it was replaced by Antigravity CLI on June 18, 2026 ([banner](https://geminicli.com/docs/extensions/)).

```bash
gemini extensions install https://github.com/kangkyunghyun/hio
```

Agents without skills: paste [snippets/AGENTS.md](snippets/AGENTS.md) into your `AGENTS.md`, `GEMINI.md`, or other instruction file.

## First run

Run `hio check --app duet`. It checks everything the app needs and lists, in order, only the steps that are still missing (exit 6). Every command that sends or reads runs the same check first and sends nothing until it passes. See [cli.md](cli.md).
