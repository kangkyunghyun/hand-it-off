# Working on this repository

Rules for coding agents (and people) changing hand-it-off.

- Keep the core (`skills/hand-it-off/scripts/hand-it-off.sh`) app-neutral. Anything that names an app, a window, or a UI label goes in an adapter (`skills/hand-it-off/adapters/<app>/`), behind the interface in `docs/adapters.md`.
- A new adapter is not merged without the checklist in `docs/adapters.md` filled in and a live-run record in the pull request.
- Bash 3.2 (the macOS default) must run every script.
- Tests never touch a real app: use a fake adapter (`tests/run.sh`) or a fake `osascript` (`tests/duet.sh`).
