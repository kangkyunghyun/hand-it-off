# Command reference

```text
hand-it-off check                          check the setup and show what to do (also: setup)
hand-it-off init                           create the work folder
hand-it-off open                           open the app's dedicated window if it is missing
hand-it-off ask [id|-] [limit] [interval]  new + post + wait; the request comes on standard input
hand-it-off new [id]                       save a request (standard input) and print its id
hand-it-off post <id>                      send a saved request
hand-it-off wait <id> [limit] [interval]   wait for the reply (defaults 1800 s, every 15 s)
hand-it-off status                         list requests and their state
hand-it-off retry <id> [--force]           move the last attempt aside so the id can be posted again
hand-it-off prompt <id>                    print the message that post would type
hand-it-off install-skill [options]        link the skill and the command (see install.md)
hand-it-off update [--check]               fast-forward the checkout
hand-it-off version
```

Every command takes `--app <app>` (default `HAND_IT_OFF_APP`, else `duet`). `wait` uses the app the id was sent to. Replies are saved to `~/.local/share/hand-it-off/outbox/<id>.md`, and `outbox/<id>.read` records how the reply was read (for Duet, how many messages were joined and their headers, the scroll steps, and whether the window went back to the bottom) and its size, or, after a read that failed, the error with the same fields.

## Files

To get a file back, ask for it by name in the request (for example "a Markdown table in weather.md"). The message asks the app to name it `<name>-<tag>.<ext>` and to put a `.md` or `.csv` file's contents in the reply between `[file:<name>]` and `[end-file:<name>]` lines, and an image as base64 (`[file:<name>;base64]`), preferring `.svg` for charts and diagrams and keeping `.png`, `.jpg`, or `.jpeg` to a few kilobytes. `wait` saves each such file of this attempt to `outbox/<id>/<name>` and adds a `## Files` list to the end of `outbox/<id>.md`. It never overwrites an existing file, refuses an image that does not decode, does not look like its type, or is larger than `HAND_IT_OFF_MAX_IMAGE_BYTES`, and warns about an SVG with a script or an external reference (open such a file in an image viewer, not a browser). Other files (PDFs) stay attached in the app's dedicated window; the list names them, and the user saves them from there.

## Setup check

`ask`, `post`, `open`, and `wait` (while a reply is pending) first check, in order: macOS, the app installed, the app running, Automation permission for System Events, Accessibility permission, the app's main window (signed in), window tabbing set to manual, the dedicated channel, and its window. If anything is missing, nothing is sent or read: the command prints only the missing steps, numbered, and exits 6. A full pass is remembered for `HAND_IT_OFF_PREFLIGHT_TTL` seconds (default 600) per version, app, and app settings; any failure or app error checks again. `check` always checks and shows every line.

## Exit codes

| Code | Meaning | Next |
|---|---|---|
| 0 | Reply saved | Use the printed result and file path |
| 1 | The app said it could not do it | Tell the user the reason |
| 2 | Error | Follow the printed next step |
| 3 | Timeout | Files are kept; run `wait <id>` later |
| 4 | Done marker without a result | The app already finished: do not send again. Look in `outbox/` and ask the user to check the app window |
| 5 | The send may have gone out (uncertain) | Do not send again. `wait <id> 300` only reads: if the reply comes, it went out. Otherwise the user checks the app window; `retry` then needs `--force` |
| 6 | Setup needed | Nothing was sent; give the printed steps to the user, then run `check` |
| 7 | Sent, but the reply could not be read or saved | Never post it again (the app already has it). Follow the printed fix and run `wait <id>`, or tell the user the reply is in the app window |

## Settings

Environment variables win over `KEY=VALUE` lines in `~/.config/hand-it-off/config` (read, never executed; another path with `HAND_IT_OFF_CONFIG`).

| Variable | Default |
|---|---|
| `HAND_IT_OFF_APP` | `duet` |
| `HAND_IT_OFF_WORKDIR` | `~/.local/share/hand-it-off` |
| `HAND_IT_OFF_BUSY_WAIT` | `300` seconds to wait while the app is frontmost |
| `HAND_IT_OFF_MAX_IMAGE_BYTES` | `524288` bytes, the largest base64 image saved from a reply |
| `HAND_IT_OFF_PREFLIGHT_TTL` | `600` seconds a passed setup check is remembered |
| `HAND_IT_OFF_DUET_CHANNEL` | `hand-it-off` |
| `HAND_IT_OFF_DUET_APP_ID` | `com.anthropic.aibo.macOS` |
| `HAND_IT_OFF_OSA_TIMEOUT` | `30` seconds per AppleScript call; at least 20 (a smaller value is raised to 20, and `check` says so) |
