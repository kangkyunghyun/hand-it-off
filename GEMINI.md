# hand-it-off (context for Gemini CLI)

This extension hands a task the user asked for to a personal agent app on this Mac (Claude Duet now) and brings the reply back. macOS only. Unofficial; not affiliated with Anthropic or Meta.

Follow the `hand-it-off` skill in `skills/hand-it-off/SKILL.md`. The command is `hand-it-off` on PATH, or `bin/hand-it-off` inside this extension's folder.

When the user asks to hand something off (for example "ask Duet", "hand this to Duet"):

1. Write a plain, self-contained request: the task, the scope, the shape of the result. Send only what the user asked to hand off.
2. Run `hand-it-off ask --app duet` with the request on standard input.
3. Exit 0: summarize the printed result with its file path and keep source URLs. 1: the app could not do it. 2: follow the printed next step. 3: run `hand-it-off wait <id>` later.
4. Never type into the app yourself and never use the user's main conversation in the app.
