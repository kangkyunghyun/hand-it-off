# Security

## What hand-it-off can do on your Mac

- It drives another app through macOS Accessibility (`osascript` and System Events). The app that runs the command (Terminal, iTerm, or your agent app) needs Accessibility permission, and macOS asks once to let it control System Events. Any program running in that app can then do the same, so grant it only to apps you trust.
- It types only into the dedicated conversation window of the target app, presses only that window's send button, and reads only the one tagged reply. It refuses buttons marked as an email recipient or draft, and it never clicks approval cards. See `docs/adapters.md`.
- It does not limit what the target app does. An app such as Claude Duet can act in your name through its own connectors (for example, sending email). Hand off only what you would ask that app yourself.
- Requests and replies are stored as plain text under `~/.local/share/hand-it-off` (or `HAND_IT_OFF_WORKDIR`). Do not hand off secrets.
- The config file `~/.config/hand-it-off/config` is read as `KEY=VALUE` lines and never executed.
- No network access of its own and no telemetry. `update` runs `git fetch` and `git pull --ff-only` in the checkout.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private vulnerability reporting on this repository (Security > Report a vulnerability). Include the macOS version, the app and its version, and the steps to reproduce.
