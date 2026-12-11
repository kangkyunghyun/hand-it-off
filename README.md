<div align="center">

# hand-it-off

**English** | [한국어](README.ko.md)

[![Release](https://img.shields.io/github/v/release/kangkyunghyun/hand-it-off)](https://github.com/kangkyunghyun/hand-it-off/releases) [![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE) [![platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey)](docs/support.md) [![CI](https://img.shields.io/github/actions/workflow/status/kangkyunghyun/hand-it-off/ci.yml?branch=main&label=CI)](https://github.com/kangkyunghyun/hand-it-off/actions/workflows/ci.yml)

Hand tasks from your coding agent to personal agent apps like Claude Duet.

[![hand-it-off demo](assets/demo.gif)](assets/demo.mp4)

[Quick start](#quick-start) | [Commands](docs/cli.md) | [Security](SECURITY.md)

</div>

You ask your coding agent (Claude Code, Codex, Antigravity, and others) to "hand this off to Duet". The agent runs `hand-it-off`, and:

- **Your main conversation stays clean.** The request goes into a dedicated conversation window of the app, not the one you use.
- **Nothing is sent twice.** It never resends a request on its own, and sends nothing while a setup step is missing.
- **The reply comes back as a file.** It waits for the reply, saves it locally, and gives it to your agent.

## Quick start

```bash
git clone https://github.com/kangkyunghyun/hand-it-off ~/.hand-it-off && ~/.hand-it-off/install.sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

The installer links the `hand-it-off` command into `~/.local/bin` (not on the default macOS PATH, hence the second line) and the skill into every coding agent it finds. It never overwrites anything. Other ways (Claude Code plugin, `npx skills`, Gemini extension) and options are in [docs/install.md](docs/install.md).

Then get Duet ready:

1. Open Claude Duet and sign in.
2. Create a channel named `hand-it-off` in the Duet sidebar.
3. Turn on Accessibility for the app that runs your agent (System Settings > Privacy & Security > Accessibility), and allow it to control System Events when macOS asks.
4. Run `hand-it-off check --app duet`.

You do not need to remember the details: `check`, and every command that would send something, lists only the steps still missing, in order, and sends nothing until they are done.

## Use

Ask your agent: "Hand this off to Duet: compare the free tiers of three public weather APIs." Or run it yourself:

```bash
echo "Compare the free tiers of three public weather APIs. Table with limits and links." | hand-it-off ask --app duet
```

The reply is printed and saved to `~/.local/share/hand-it-off/outbox/<id>.md`. Commands, exit codes, and settings: [docs/cli.md](docs/cli.md).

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

- hand-it-off drives the app through macOS Accessibility, so the app that runs it can control other apps. Grant that only to apps you trust.
- It types only into the app's dedicated window, presses only that window's own Send button, reads only the one tagged reply, and never sends a request twice on its own.
- An app like Duet can act in your name through its own connectors (for example, email). hand-it-off does not limit what the app does.

Details and a Claude Code allow list: [SECURITY.md](SECURITY.md).

## Limitations

- macOS only.
- Duet was tested with Korean UI only; English UI is untested.
- To read a reply longer than the window, hand-it-off scrolls the dedicated window's message list (never the main window) and leaves it scrolled to the bottom.

More: [docs/limitations.md](docs/limitations.md).

## Roadmap and development

Next: the Muse adapter; an MCP server and a listing in the official Claude Code plugin directory later. To work on hand-it-off or add an app, see [AGENTS.md](AGENTS.md) and [docs/adapters.md](docs/adapters.md).

## Disclaimer

hand-it-off is an independent project. It is not affiliated with, endorsed by, or sponsored by Anthropic or Meta. Claude Duet and Muse are named only as the apps it works with; their names belong to their owners.

## License

[MIT](LICENSE)
