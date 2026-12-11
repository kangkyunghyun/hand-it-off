# hand-it-off (context for Gemini CLI)

This extension hands a task the user asked for to a personal agent app on this Mac (Claude Duet now) and brings the reply back. macOS only. Unofficial; not affiliated with Anthropic or Meta.

Follow the `hand-it-off` skill in `skills/hand-it-off/SKILL.md`. The command is `hand-it-off` on PATH, or `bin/hand-it-off` inside this extension's folder.

Before the first request, run `hand-it-off check --app duet`; if it exits 6, give the printed steps to the user and wait.

When the user asks to hand something off (for example "ask Duet", "hand this to Duet"):

1. Write a plain, self-contained request: the task, the scope, the shape of the result. Send only what the user asked to hand off.
2. Run `hand-it-off ask --app duet` with the request on standard input.
3. Exit codes (the table in SKILL.md is the reference):
   - 0: summarize the printed result with its file path and keep source URLs.
   - 1: the app could not do it; tell the user why.
   - 2: follow the printed next step.
   - 3: timeout; run `hand-it-off wait <id>` later.
   - 4: done marker without a result: the app already finished the work, so do not send it again. Look in the work folder's `outbox/` for the result and tell the user the reply is in the dedicated app window.
   - 5: the send may have gone out. Do not send again. Run `hand-it-off wait <id> 300` (it only reads): if the reply comes, it went out and is saved. Otherwise ask the user to check the dedicated app window; only if the user confirms nothing was sent, run `retry <id> --force`, then `post <id>`.
   - 6: setup needed; nothing was sent. Give the printed steps to the user in order, then run `hand-it-off check --app duet` again.
   - 7: the request went out, but its reply could not be read or saved. Never post it again on your own. If the message names a fix, do it and run `hand-it-off wait <id>`; otherwise tell the user the reply is in the dedicated app window, and send a new request only if the user asks.
4. Never type into the app yourself and never use the user's main conversation in the app.
