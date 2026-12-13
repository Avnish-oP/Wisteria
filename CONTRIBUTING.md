# Contributing to Wisteria

Bug reports, usability feedback, and pull requests are welcome. For larger changes, open an issue first so we can discuss how the change fits the flame-to-focus flow.

## Report an issue

Include your Wisteria version, macOS version, Mac architecture, and the steps to reproduce the problem. Tell us what you expected and what happened. A screenshot from an empty or sample workspace is helpful for visual issues.

Keep API keys, personal task titles, and workspace exports out of public issues and pull requests.

## Develop locally

Wisteria is a SwiftUI and AppKit app. It builds with the Xcode command-line tools on macOS and has no third-party build dependencies.

```sh
./test.sh
./build.sh
```

Use an isolated workspace for UI testing.

```sh
test_workspace=$(mktemp -d)
open -n build/Wisteria.app --args --workspace "$test_workspace/workspace.json" --show
```

- `Sources/Panel.swift` and `Sources/Theme.swift` contain the desktop panels and shared styles.
- `Sources/Assistant.swift` and the view files contain the app flows.
- `Sources/Work.swift`, `Sources/Planning.swift`, and `Sources/Recurrence.swift` contain the saved workspace, focus, and scheduling rules.
- `Tests/WorkflowChecks.swift` exercises workspace persistence, scheduling, focus, and mocked AI responses. The tests run without an OpenRouter key.

## Open a pull request

Keep the change focused. Add or update workflow checks for state and scheduling changes. For UI changes, include a screenshot or short recording and describe the Mac flows you tested. Call out changes to the workspace JSON so reviewers can check compatibility with existing installs.

## Prepare a release

Update the marketing and build versions in `Info.plist` and add a changelog entry. Run `./test.sh` and `./package.sh`. Verify the image by mounting it and launching the app in an isolated workspace.

A pushed tag such as `v0.2.0` must match the marketing version in `Info.plist`. The release workflow builds the Apple silicon DMG, verifies it, and attaches it with its checksum to the versioned GitHub release.
