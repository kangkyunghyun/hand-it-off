<!-- hand-it-off: paste this block into AGENTS.md, GEMINI.md, CLAUDE.md, or your agent's instruction file.
     Use it for agents that do not load SKILL.md skills. Requires the hand-it-off command on PATH
     (./install.sh does that) or the full path to bin/hand-it-off in a clone. -->

## Handing tasks to an agent app (hand-it-off)

When the user asks to hand a task off to an agent app on this Mac (for example "ask Duet", "hand this to Duet"):

0. Run `hand-it-off check --app duet` first. If it exits 6, give the printed steps to the user, in order, and wait until they are done.
1. Write the request as plain, self-contained text: the task, the scope, and the shape of the result. Send only what the user asked to hand off.
2. Run `hand-it-off ask --app duet` with the request on standard input. It can take minutes; run it in the background if you can.
3. Exit codes:
   - 0: the result is printed and saved under `~/.local/share/hand-it-off/outbox/<id>.md`; summarize it with the path and keep source URLs.
   - 1: the app could not do it; tell the user why.
   - 2: follow the printed next step.
   - 3: timeout; run `hand-it-off wait <id>` later.
   - 4: done marker without a result: the app already finished the work, so do not send it again. Look in the work folder's `outbox/` for the result and tell the user the reply is in the dedicated app window.
   - 5: the send may have gone out. Do not send again. Run `hand-it-off wait <id> 300` (it only reads): if the reply comes, it went out and is saved. Otherwise ask the user to check the dedicated app window; only if the user confirms nothing was sent, run `retry <id> --force`, then `post <id>`.
   - 6: setup needed; nothing was sent. Give the printed steps to the user in order, then run `hand-it-off check --app duet` again.
   - 7: the request went out, but its reply could not be read or saved. Never post it again on your own. If the message names a fix, do it and run `hand-it-off wait <id>`; otherwise tell the user the reply is in the dedicated app window, and send a new request only if the user asks.
4. Never type into the app yourself, and never use the user's main conversation in the app. Run `hand-it-off help` for all commands.
