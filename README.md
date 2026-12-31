<p align="center"><img src="docs/icon.png" width="128" alt="YarBar icon"></p>
<h1 align="center">YarBar</h1>
<p align="center">A ginger cat in your MacBook's Touch Bar that shows what Claude Code is doing and lets you answer it.</p>
<p align="center"><b>English</b> · <a href="README.fa.md">فارسی</a> · <a href="README.ru.md">Русский</a></p>

![The YarBar panel](docs/panel.png)

*Illustration. The real panel uses the macOS system font.*

## What it does

![The five states of the cat](docs/states.gif)

- **Status:** ready, working, needs you, done or error, with the project name, current tool and time.
- **Tokens:** new input (↑), output (↓) and cached input for the session.
- **Context:** how full the context window is.
- **Limits:** how much of your 5-hour and 7-day plan limits is used.
- **Answers:** when Claude asks for permission, tap **Allow**, **Always** or **Deny**. Single questions with up to four options become buttons too.

## Requirements

- A MacBook Pro with a Touch Bar, Intel or Apple silicon
- macOS 12 or later
- Claude Code running on that Mac. YarBar can't see regular Claude chats or cloud sessions.

## Install

1. Download `YarBar-….dmg` from [Releases](../../releases/latest).
2. Open it and drag **YarBar** into **Applications**.
3. Open YarBar from Applications. macOS will block it the first time, because the app is not notarized by Apple.
4. Go to **System Settings › Privacy & Security**, scroll down to **Security** and click **Open Anyway**. Do this only if you trust the source; all of the code is in this repository.
5. Click **Connect** when YarBar asks to connect to Claude Code.
6. Close and reopen any Claude Code sessions that are already running.

To start it automatically, click the cat in the menu bar and choose **Start at Login**.

### Build it yourself

This avoids the macOS warning. Download the source (**Code › Download ZIP**), then in Terminal, inside the folder:

    bash install.sh

If Apple's Command Line Tools are missing, the script offers to install them.

## Use

- **Tap the cat** in the Touch Bar to open the panel. It stays open until you tap the X.
- **Long command?** Swipe it sideways to read all of it before you allow it.
- **The prompt in Claude stays open too.** Whichever answer comes first counts.
- **Open** jumps to the app where the session runs.
- **Click the cat in the menu bar** for sounds, automatic opening and **Preview All States**.

## Troubleshooting

| Problem | Try this |
|---|---|
| No cat in the Touch Bar | In System Settings › Keyboard › Touch Bar Settings, turn on the Control Strip. Then choose **Bring Cat Back to Touch Bar** from the menu. |
| "Waiting for Claude" | Reopen your Claude Code session and send a message. If it stays, choose **Connect to Claude Code…** from the menu. |
| Limits say "Log in to CLI" | In Terminal, run `claude`, then `/login`. |
| Limits say "No claude CLI" | Install the `claude` command. Everything else works without it. |
| Permission buttons don't appear | Check that **Answer Permissions from Touch Bar** is on. Plans, multi-part questions and very long commands can only be answered in Claude. |

If you built from source, `bash install.sh --check` tests the whole chain.

## Privacy

- YarBar has no network code of its own and collects nothing.
- For limits it runs `claude -p "/usage"` every 5 minutes while you work. The `claude` command uses its own login, which YarBar never sees.
- It adds hooks to `~/.claude/settings.json`, and a status line if you have none. The old file is backed up next to it.
- It keeps project names, conversation titles, tool names and token counts in `~/Library/Application Support/YarBar`. A permission request, including its command, is stored there only until it is answered.

## Uninstall

1. Click the cat in the menu bar and choose **Disconnect from Claude Code…**
2. Turn off **Start at Login**, then choose **Quit YarBar**.
3. Move YarBar to the Trash. You can also delete `~/Library/Application Support/YarBar`.

If you installed with the script: `bash install.sh --uninstall`

## Good to know

- Apple has no official API for a permanent Touch Bar item, so a macOS update could break YarBar.
- Requests from subagents can be answered here for 30 seconds, others for about 9 minutes. After that, answer in Claude.
- Token counts leave out subagents.
- YarBar has only been tried on an Apple silicon Mac so far. If you have an Intel Touch Bar Mac, please open an issue and say how it went.

## For developers

- `Sources/Shared/Cat.swift` is the pixel art: every letter is one pixel.
- `bash scripts/make-dmg.sh` builds the disk image.
- To make a release, change `VERSION` and run `bash scripts/release.sh`. It builds, tests, pushes and uploads the `.dmg` to a draft release.

## License

[MIT](LICENSE). YarBar is an unofficial project and is not affiliated with or endorsed by Anthropic or Apple.
