# Changelog

## 0.1.0 (unreleased)

- First version: `hand-it-off.sh` with `check`, `init`, `open`, `ask`, `new`, `post`, `wait`, `status`, `retry`, `prompt`, each taking `--app <app>`.
- App-neutral core plus one adapter per app (`skills/hand-it-off/adapters/<app>/adapter.sh`, interface in `docs/adapters.md`).
- Claude Duet adapter: sends to one dedicated channel window, reads back one tagged chat reply, refuses email-draft send buttons, never closes the channel window.
- Muse adapter placeholder: answers "not implemented yet".
- Waits while the app is frontmost; stops if the input box has text.
- Safety fixes from review: only bundled adapters load; the core checks the app's state before every send and the reply markers before saving; any failure after pressing send is uncertain and never resent; a failed window check is an error, not "standalone"; per-id attempt counter for tags; the end marker must be the message's last line; empty replies are failures; every AppleScript call has a time limit; the adapter checks the input again right before pressing.
- Second review: exit code 5 for an uncertain send, `retry --force` required after one, and `status` shows it; Duet's main window is never taken as the dedicated window and titles compare case-sensitively; exactly one Send button or none is pressed; a reservation re-checks the state; the config file cannot set the osascript program; the AppleScript time limit must be a positive whole number; an unreadable input box stops the send.
