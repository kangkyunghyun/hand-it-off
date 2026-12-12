# Command reference

```text
hio check                          check the setup and show what to do (also: setup)
hio init                           create the work folder
hio open                           open the app's dedicated window if it is missing
hio ask [id|-] [limit] [interval]  new + post + wait; the request comes on standard input
hio new [id]                       save a request (standard input) and print its id
hio post <id>                      send a saved request
hio wait <id> [limit] [interval]   wait for the reply (defaults 1800 s, every 15 s)
hio status                         list requests and their state
hio retry <id> [--force]           move the last attempt aside so the id can be posted again
hio prompt <id>                    print the message that post would type
hio install-skill [options]        link the skill and the command (see install.md)
hio update [--check]               fast-forward the checkout
hio version
```

`hand-it-off` is the old name of this command. It still runs `hio` with the same arguments, prints one line to standard error saying so, and will be removed in a later release.

Every command takes `--app <app>` (default `HIO_APP`, else `duet`). To hand a task over without waiting, run `new` and then `post`; `wait` reads the reply later. `wait` uses the app the id was sent to. Replies are saved to `~/.local/share/hio/outbox/<id>.md`, and `outbox/<id>.read` records how the reply was read (for Duet, how many messages were joined and their headers, the scroll steps, and whether the window went back to the bottom) and its size, or, after a read that failed, the error with the same fields.

## Files

To get a file back, ask for it by name in the request (for example "a Markdown table in weather.md"). The message asks the app to name it `<name>-<tag>.<ext>` and to put a `.md` or `.csv` file's contents in the reply between `[file:<name>]` and `[end-file:<name>]` lines, and an image as base64 (`[file:<name>;base64]`), preferring `.svg` for charts and diagrams and keeping `.png`, `.jpg`, or `.jpeg` to a few kilobytes. `wait` saves each such file of this attempt to `outbox/<id>/<name>` and adds a `## Files` list to the end of `outbox/<id>.md`. It never overwrites an existing file, refuses an image that does not decode, does not look like its type, or is larger than `HIO_MAX_IMAGE_BYTES`, and warns about an SVG with a script or an external reference (open such a file in an image viewer, not a browser). Other files (PDFs) stay attached in the app's dedicated window; the list names them, and the user saves them from there.

## Setup check

`ask`, `post`, `open`, and `wait` (while a reply is pending) first check, in order: macOS, the app installed, the app running, Automation permission for System Events, Accessibility permission, the app's main window (signed in), window tabbing set to manual, the dedicated channel, and its window. For Muse: macOS, `HIO_MUSE_MAIN_CHAT=yes`, Muse installed and running, Accessibility permission, Muse's chat window, its input box (English or Korean labels), and its message list. For Pickle: macOS, `HIO_PICKLE_MAIN_CHAT=yes`, Pickle installed and running, Accessibility permission, its chat window, the main chat shown, its input box, and its message list. If anything is missing, nothing is sent or read: the command prints only the missing steps, numbered, and exits 6. A full pass is remembered for `HIO_PREFLIGHT_TTL` seconds (default 600) per version, app, and app settings; any failure or app error checks again. `check` always checks and shows every line.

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

Environment variables win over `KEY=VALUE` lines in `~/.config/hio/config` (read, never executed; another path with `HIO_CONFIG`).

The old names still work: `HAND_IT_OFF_*`, in the environment or the config file, counts as the `HIO_*` setting of the same name unless that is set. When neither `HIO_CONFIG` nor `HIO_WORKDIR` points somewhere else, the first run moves `~/.config/hand-it-off/config` to `~/.config/hio/config` and `~/.local/share/hand-it-off` to `~/.local/share/hio`, each only if the new path does not exist yet. It copies into a new, uniquely named temporary folder next to the new path, renames the copy into place, checks that it matches the old path, and only then removes the old path; if any step fails, its copy is removed and the old path is left as it was and used.

| Variable | Default |
|---|---|
| `HIO_APP` | `duet` |
| `HIO_WORKDIR` | `~/.local/share/hio` |
| `HIO_BUSY_WAIT` | `300` seconds to wait while the app is frontmost |
| `HIO_MAX_IMAGE_BYTES` | `524288` bytes, the largest base64 image saved from a reply |
| `HIO_PREFLIGHT_TTL` | `600` seconds a passed setup check is remembered |
| `HIO_DUET_CHANNEL` | `hand-it-off` |
| `HIO_DUET_APP_ID` | `com.anthropic.aibo.macOS` |
| `HIO_MUSE_MAIN_CHAT` | unset (off). Exactly `yes` lets `--app muse` type into and read your main Muse chat; see [Muse](../README.md#muse-opt-in-uses-your-main-chat) |
| `HIO_MUSE_APP_ID` | `com.meta.endo` |
| `HIO_PICKLE_MAIN_CHAT` | unset (off). Exactly `yes` lets `--app pickle` type into and read your main Pickle chat; see [Pickle](../README.md#pickle-opt-in-uses-your-main-chat) |
| `HIO_PICKLE_APP_ID` | `com.pickle.desktop` |
| `HIO_OSA_TIMEOUT` | `30` seconds per AppleScript call; at least 20 (a smaller value is raised to 20, and `check` says so) |
