<div align="center">

# hio

**English** | [한국어](README.ko.md)

[![Release](https://img.shields.io/github/v/release/kangkyunghyun/hio)](https://github.com/kangkyunghyun/hio/releases) [![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE) [![platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey)](docs/support.md) [![CI](https://img.shields.io/github/actions/workflow/status/kangkyunghyun/hio/ci.yml?branch=main&label=CI)](https://github.com/kangkyunghyun/hio/actions/workflows/ci.yml)

**hio, hand it off.** Hand tasks from your coding agent to personal agent apps like Claude Duet.

[![hio demo](assets/demo.gif)](assets/demo.mp4)

[Quick start](#quick-start) | [Commands](docs/cli.md) | [Security](SECURITY.md)

</div>

You ask your coding agent (Claude Code, Codex, Antigravity, and others) to "hand this off to Duet". The agent runs `hio`, and:

- **Your main conversation stays clean.** The request goes into a dedicated conversation window of the app, not the one you use.
- **Nothing is sent twice.** It never resends a request on its own, and sends nothing while a setup step is missing.
- **The reply comes back as a file.** It waits for the reply, saves it locally, and gives it to your agent.

## Quick start

```bash
git clone https://github.com/kangkyunghyun/hio ~/.hio && ~/.hio/install.sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

The installer links the `hio` command into `~/.local/bin` (not on the default macOS PATH, hence the second line) and the skill into every coding agent it finds. It never overwrites anything. Other ways (Claude Code plugin, `npx skills`, Gemini extension) and options are in [docs/install.md](docs/install.md).

Then get Duet ready:

1. Open Claude Duet and sign in.
2. Create a channel named `hand-it-off` in the Duet sidebar.
3. Turn on Accessibility for the app that runs your agent (System Settings > Privacy & Security > Accessibility), and allow it to control System Events when macOS asks.
4. Run `hio check --app duet`.

You do not need to remember the details: `check`, and every command that would send something, lists only the steps still missing, in order, and sends nothing until they are done.

## Coming from hand-it-off

hio was called hand-it-off before, and existing installs keep working:

- `hand-it-off` still runs `hio` with the same arguments and prints one line saying so. It will be removed in a later release.
- `HAND_IT_OFF_*` settings still work. If both names are set, `HIO_*` wins.
- The first run moves `~/.config/hand-it-off/config` and `~/.local/share/hand-it-off` to `~/.config/hio/config` and `~/.local/share/hio`, unless the new paths already exist. If the move fails, the old files stay where they are and are used.
- The Duet channel is still `hand-it-off` by default, so the channel you made keeps working.
- If you installed with `install.sh`, run `~/.hand-it-off/update.sh`, then `~/.hand-it-off/install.sh` once. It links the skill and the command as `hio` and removes the old skill links. The old GitHub address redirects here.

## Use

Ask your agent: "Hand this off to Duet: compare the free tiers of three public weather APIs." Or run it yourself:

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | hio ask --app duet
```

The reply is printed and saved to `~/.local/share/hio/outbox/<id>.md`. Commands, exit codes, and settings: [docs/cli.md](docs/cli.md).

To hand a task over without waiting for the reply, use `new` and `post`: `echo "..." | hio new` prints an id, `hio post <id>` sends it and returns. `hio wait <id>` fetches the reply later.

## Muse (opt-in, uses your main chat)

Muse by Meta has no conversation that hio could have to itself, so with `--app muse` hio **types into your main Muse chat and reads that chat**. It is off until you turn it on:

```bash
echo 'HIO_MUSE_MAIN_CHAT=yes' >> ~/.config/hio/config
hio check --app muse
```

What it does there:

- **Reading.** It reads the chat through Accessibility, without clicking or scrolling. It looks only at its own request (a line `[hio request <id>-<n>]`) and the reply Muse writes after it. Everything before the request is dropped in code and never saved, printed, or logged. Other Muse messages after it (a "working on it" note, notifications) are skipped too.
- **Sending.** Muse's input box cannot be filled through Accessibility, so each send brings Muse to the front for about a second (1.5 to 1.7 s in three live runs), clicks the middle of the input box, pastes the request, and presses Return. Then it puts back the app that was in front, the pointer position, and the clipboard (every item and type).
  - It starts only when Muse is not the frontmost app, the input box is empty, and the keyboard and mouse have been idle for 2 seconds.
  - Keys you type during that second can still land in Muse. If hio notices input after its own, it clears the box and does not send.
- **Results.** Muse shows replies formatted, so hio rebuilds the Markdown from the screen: headings, lists, tables, and code blocks come back with their lines, columns, and indentation, while bold and italics are lost and a link comes back as `text (address)`. Muse also shows some characters typographically (`---` as `—`, some straight quotes as curly ones), and hio reads them as shown.

## Pickle (opt-in, uses your main chat)

Pickle has no conversation that hio could have to itself, so with `--app pickle` hio **types into your main Pickle chat (기본 채팅) and reads that chat**. It is off until you turn it on:

```bash
echo 'HIO_PICKLE_MAIN_CHAT=yes' >> ~/.config/hio/config
hio check --app pickle
```

Only the exact value `yes` turns it on. What it does there:

- **Sending.** Through Accessibility only: it sets the input box to the request and presses the Send button next to it. Unlike Muse, Pickle is not brought to the front, and the clipboard, keyboard, and pointer are not used. It sends only while Pickle is not the frontmost app, the main chat is the one shown, and the input box is empty. Right before pressing, it checks again that the box holds exactly the request.
- **Reading.** It reads the chat without clicking or scrolling. It looks only at its own request (a line `[hio request <id>-<n>]`) and the reply Pickle writes after it. Everything before the request, such as mail summaries, is dropped in code and never saved, printed, or logged. Other messages after it are skipped too.
- **What Pickle does.** The request asks Pickle to answer only in the chat and not to send, reply to, forward, delete, or archive mail, or change calendar events, contacts, or tasks. hio cannot enforce that; Pickle decides.

## Supported

macOS only.

| Target app | Status |
|---|---|
| Claude Duet | supported |
| Muse by Meta | planned |

| Coding agent | Status |
|---|---|
| Claude Code, Codex, Antigravity CLI | tested |
| Gemini CLI, Grok Build | documented, not tested |
| GitHub Copilot CLI | planned |

Skill folders, docs, and what was tested: [docs/support.md](docs/support.md).

## Security

- hio drives the app through macOS Accessibility, so the app that runs it can control other apps. Grant that only to apps you trust.
- It types only into the app's dedicated window, presses only that window's own Send button, reads only the one tagged reply, and never sends a request twice on its own.
- An app like Duet can act in your name through its own connectors (for example, email). hio does not limit what the app does.

Details and a Claude Code allow list: [SECURITY.md](SECURITY.md).

## Limitations

- macOS only.
- Duet was tested with Korean UI only; English UI is untested. Muse was tested with Korean UI only.
- To read a reply longer than the window, hio scrolls the dedicated window's message list (never the main window) and leaves it scrolled to the bottom.

More: [docs/limitations.md](docs/limitations.md).

## Roadmap and development

Next: an MCP server and a listing in the official Claude Code plugin directory. To work on hio or add an app, see [AGENTS.md](AGENTS.md) and [docs/adapters.md](docs/adapters.md).

## Disclaimer

hio is an independent project. It is not affiliated with, endorsed by, or sponsored by Anthropic or Meta. Claude Duet and Muse are named only as the apps it works with; their names belong to their owners.

## License

[MIT](LICENSE)
