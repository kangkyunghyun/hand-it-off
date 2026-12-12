# Working on this repository

Rules for coding agents (and people) changing hio.

## Layout

- `bin/hio`: the command. App-neutral core: ids and tags, state files, waiting, polling, settings, install-skill, update. `bin/hand-it-off`: the old command name, a thin alias that runs `bin/hio`; the core also reads the old `HAND_IT_OFF_*` settings and moves the old config file and work folder (`tests/rename.sh`).
- `adapters/<app>/adapter.sh`: everything app-specific, behind the interface in `docs/adapters.md`. `adapters/duet/` uses a dedicated channel window. `adapters/muse/` and `adapters/pickle/` are the exceptions that work in the user's main chat (see below).
- `skills/hio/SKILL.md`: the skill, in the open Agent Skills format. No agent-specific fields.
- `.claude-plugin/`, `gemini-extension.json`, `GEMINI.md`: install manifests. `install.sh`, `uninstall.sh`, `update.sh`: thin wrappers around `bin/hio`.

## Rules

- Keep the core app-neutral. Anything that names an app, a window, or a UI label goes in an adapter.
- A new adapter is not merged without the checklist in `docs/adapters.md` filled in and a live-run record in the pull request. The core loads only adapters bundled in `adapters/`.
- Bash 3.2 (the macOS default) must run every script. No associative arrays, no `mapfile`, no `${var,,}`.
- The version lives only in `VERSION`. When you bump it, update `gemini-extension.json` and add a `CHANGELOG.md` section; `tests/manifests.sh` fails otherwise.
- README.md and README.ko.md say the same things. Change both in the same commit.
- Never write code that closes the user's windows, selects rows in the user's main window, clicks approval cards, or presses buttons outside the dedicated window's composer.
- Exception, Muse only: Muse has no conversation hio can have to itself, so `adapters/muse/` types into and reads the user's main chat, and only when the user set `HIO_MUSE_MAIN_CHAT=yes`. Its reader must drop every message before this attempt's request line in code and never put another message's text into output, logs, or error messages (`tests/muse-read.js` checks this).
- Exception, Pickle only: the same holds for `adapters/pickle/`, turned on by `HIO_PICKLE_MAIN_CHAT=yes` (exactly), with `tests/pickle-read.js` checking its reader. No other adapter may use a main conversation unless a reviewed change adds the same opt-in and checks.
- Tests never touch a real app: use a fake adapter (`tests/run.sh`) or a fake `osascript` (`tests/duet.sh`). A live test against a real app is manual and goes in the PR description.

## Before you push

```bash
shellcheck bin/hio bin/hand-it-off install.sh uninstall.sh update.sh adapters/*/adapter.sh tests/*.sh
for t in tests/*.sh; do bash "$t"; done
for f in adapters/*/*.applescript; do osacompile -o /tmp/x.scpt "$f"; done   # macOS only
for f in adapters/*/*.js; do osacompile -l JavaScript -o /tmp/x.scpt "$f"; done   # macOS only
node tests/muse-read.js   # the Muse reply picker on made-up trees (any OS with node)
node tests/muse-send.js   # the Muse send rules (any OS with node)
node tests/pickle-read.js; node tests/pickle-send.js   # Pickle reply picker and send rules (any OS with node)
```
