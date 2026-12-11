# Changelog

All notable changes are listed here. Versions follow [Semantic Versioning](https://semver.org/). The version number lives only in `VERSION`; CI checks that `gemini-extension.json` and this file agree with it.

When you change README.md, change README.ko.md in the same commit (see AGENTS.md).

## 0.1.0 (unreleased)

- `hand-it-off` command (`bin/hand-it-off`): `ask`, `new`, `post`, `wait`, `status`, `retry`, `prompt`, `check`, `init`, `open`, each taking `--app <app>`; `install-skill`, `update`, `version`.
- App-neutral core plus one adapter per app (`adapters/<app>/adapter.sh`, interface in `docs/adapters.md`).
- Claude Duet adapter: sends to one dedicated channel window, reads back one tagged chat reply, refuses email-draft send buttons, never closes the channel window.
- Muse adapter placeholder: answers "not implemented yet".
- Waits while the app is frontmost; stops if the input box has text.
- Safety fixes from review: only bundled adapters load; the core checks the app's state before every send and the reply markers before saving; any failure after pressing send is uncertain and never resent; a failed window check is an error, not "standalone"; per-id attempt counter for tags; the end marker must be the message's last line; empty replies are failures; every AppleScript call has a time limit; the adapter checks the input again right before pressing.
- Install: `install.sh`, `uninstall.sh`, `update.sh` (thin wrappers around `hand-it-off install-skill` and `update`), a Claude Code plugin marketplace (`.claude-plugin/marketplace.json`), a Gemini CLI extension manifest, and `npx skills add`.
- Second review: exit code 5 for an uncertain send, `retry --force` required after one, and `status` shows it; Duet's main window is never taken as the dedicated window and titles compare case-sensitively; exactly one Send button or none is pressed; a reservation re-checks the state; the config file cannot set the osascript program; the AppleScript time limit must be a positive whole number; an unreadable input box stops the send.
- Install: `--bin` must be an absolute folder (empty, blank, relative, or `/` is refused before anything is linked); the install output and README show the `~/.zshrc` line for `~/.local/bin`; SKILL.md finds the command through the skill folder's real location. README: Copilot CLI plugin commands removed (unverified), a narrower Claude Code allow list, and the Gemini CLI replacement note. GEMINI.md and the AGENTS.md snippet list every exit code, checked against SKILL.md by `tests/manifests.sh`.
