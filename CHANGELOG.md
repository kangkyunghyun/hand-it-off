# Changelog

## 0.1.0 (unreleased)

- First version: `hand-it-off.sh` with `check`, `init`, `open`, `ask`, `new`, `post`, `wait`, `status`, `retry`, `prompt`, each taking `--app <app>`.
- App-neutral core plus one adapter per app (`skills/hand-it-off/adapters/<app>/adapter.sh`, interface in `docs/adapters.md`).
- Claude Duet adapter: sends to one dedicated channel window, reads back one tagged chat reply, refuses email-draft send buttons, never closes the channel window.
- Muse adapter placeholder: answers "not implemented yet".
- Waits while the app is frontmost; stops if the input box has text.
