# Changelog

All notable changes are listed here. Versions follow [Semantic Versioning](https://semver.org/). The version number lives only in `VERSION`; CI checks that `gemini-extension.json` and this file agree with it.

When you change README.md, change README.ko.md in the same commit (see AGENTS.md).

## 0.1.0 (2026-12-11)

First public version.

### Added

- `hand-it-off` command (`bin/hand-it-off`): `ask`, `new`, `post`, `wait`, `status`, `retry`, `prompt`, `check` (also `setup`), `init`, `open`, each taking `--app <app>`; plus `install-skill`, `update`, `version`. See `docs/cli.md`.
- Setup check before every command that sends or reads: macOS, the app installed and running, Automation and Accessibility permissions, the app's main window, window tabbing, the dedicated channel, and its window. Anything missing stops the command with exit code 6 and numbered steps for the user; a full pass is cached for 10 minutes.
- App-neutral core plus one adapter per app (`adapters/<app>/`, interface in `docs/adapters.md`). Only adapters bundled in the repository are loaded.
- Claude Duet adapter: types into one dedicated channel window (never Duet's main window), presses its composer's Send button only when exactly one exists and never an email-draft button, reads back one tagged reply, and never closes the window. Every AppleScript call has a time limit.
- Muse by Meta adapter placeholder: answers "not implemented yet".
- Safety: the core checks the app's state before every send and the reply markers before saving; anything that goes wrong after pressing send is "uncertain" (exit code 5) and is never resent without `retry --force`; per-request attempt counter for tags; empty replies are failures.
- Install: `install.sh`, `uninstall.sh`, `update.sh` (thin wrappers around `hand-it-off install-skill` and `update`), a Claude Code plugin marketplace, a Gemini CLI extension manifest, and `npx skills add`. See `docs/install.md`.
- Docs: `docs/install.md`, `docs/cli.md`, `docs/support.md`, `docs/limitations.md`, `docs/adapters.md`, `SECURITY.md`, `AGENTS.md`, `RELEASING.md`, README in English and Korean.
- MIT license.
