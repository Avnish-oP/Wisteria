<p align="center"><img src="Assets/Wisteria.png" width="110" alt="Wisteria app icon"></p>

# Wisteria

**A small flame on the edge of your Mac that helps you decide what to work on next.**

Wisteria started with a familiar problem. It's easy to clear a reminder and forget the work behind it. Wisteria keeps a compact flame within reach. Click it when you have time to work, choose a task or a smaller step, and start a focus session from the same panel.

[Download Wisteria](https://github.com/Avnish-oP/Wisteria/releases) · [Report an issue](https://github.com/Avnish-oP/Wisteria/issues) · [Contribute](CONTRIBUTING.md)

## Get started

1. Open the [latest release](https://github.com/Avnish-oP/Wisteria/releases/latest) and download the DMG for your Mac. The v0.2.0 release targets **Apple silicon** and **macOS 15 or later**.
2. Open the image, drag **Wisteria** into **Applications**, and launch it. The public build is ad hoc signed and has no Apple notarization. macOS may require additional approval to open it.
3. Click the flame at the edge of your screen. Add a task, choose how much time you have, and select **Start working**.

To upgrade, quit Wisteria before replacing the app in Applications. Your workspace lives in Application Support. To keep a separate backup, copy `~/Library/Application Support/Wisteria/workspace.json` before upgrading.

## What you can do

| Feature | How it helps |
| --- | --- |
| **Up next** | Get a task recommendation based on urgency, available time, and recent work. |
| **Projects and subtasks** | Organize work by project, add steps manually, or edit and accept AI suggestions. **Accept & start** saves the selected steps and starts focus on the one you choose. |
| **Learning objectives** | Track lessons and see how your progress compares with your goal. |
| **Reminders and recurring tasks** | Schedule alternate days or specific weekdays. For missed tasks, choose a fresh start or carry unfinished work forward. |
| **Focus and review** | Track sessions, see each subtask’s time roll up to its parent, and review weekly or monthly totals. |

## Optional AI

Add your own OpenRouter key in **Settings → OpenRouter** to generate smaller steps and lesson ideas. Wisteria stores the key in macOS Keychain and uses OpenRouter’s free model router. Availability can vary. If suggestions are unavailable, write a step manually and start focus immediately.

When AI is requested, Wisteria sends the task title and time limit, or the learning objective and progress unit, to OpenRouter. Your workspace and focus history are stored locally. macOS may request Keychain authorization after a reinstall or update. Choose **Authorize saved key** in Settings if Wisteria reports an access error.

## Build from source

Install the Xcode command-line tools on macOS, then run these commands from the repository root.

```sh
./test.sh
./build.sh
open build/Wisteria.app
```

`build.sh` creates a native build for the host Mac. For a versioned DMG and SHA-256 checksum, run `./package.sh`.

See [CONTRIBUTING.md](CONTRIBUTING.md) for source layout and testing, and [CHANGELOG.md](CHANGELOG.md) for release history.
