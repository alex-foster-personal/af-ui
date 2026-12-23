# af-ui

A small SwiftUI and AppKit library with a dark palette, a few styled components, window snapshots and an optional hand-off to a coding agent in a terminal. It is for people building their own small macOS panels and menu bar tools who want them to look alike.

Started Tue 13 Oct 2026 as a private tool. This public copy was cleaned up and published, with a fresh history, on Wed 23 Dec 2026.

![The library's own components drawn off screen, in the standard and the glow look: tabs, a card, section titles, a chip in each tone and the four button weights.](docs/components.png)

## Requirements

- macOS 14 or later
- Swift 5.9 or later (Xcode or the Command Line Tools)
- For `@State` in your own views with the macOS 27 SDK: full Xcode. The Command Line Tools lack the plugin that macro needs. Without Xcode, declare `typealias ViewState = SwiftUI.State` and write `@ViewState`, as this package does.
- For the agent hand-off only: a terminal app that runs `.command` files, and a coding agent's command line program

## Install

Add it to your package:

```swift
platforms: [.macOS(.v14)],
dependencies: [
    .package(url: "https://github.com/alex-foster-personal/af-ui", branch: "main"),
],
targets: [
    .executableTarget(name: "ExamplePanel", dependencies: [.product(name: "AFUI", package: "af-ui")]),
]
```

Nothing is installed on the system.

## Use

### Look and components

```swift
import AFUI
import SwiftUI

enum Page: Hashable { case status, logs }

struct PanelView: View {
    @State private var page = Page.status

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.gap) {
            AFTabBar(selection: $page, items: [
                .init(.status, "Status", symbol: "gauge"),
                .init(.logs, "Logs", symbol: "text.alignleft"),
            ])
            AFSectionTitle("Services")
            HStack {
                Text("example.com")
                AFChip("up", tone: Palette.ok.color)
                Spacer()
                AFIconButton("arrow.clockwise", help: "Refresh") {}
            }
            .afCard()
            Button("Restart") {}.buttonStyle(.afPrimary)
        }
        .padding(Metric.pad)
        .afWindow()
    }
}
```

| Piece | What it is |
|:--|:--|
| `Palette`, `Metric` | colours, spacing and radius steps. Dark only |
| `.afWindow()` | apply once on a window's root view: background, text, accent, dark scheme |
| `.afCard()`, `.afWell()`, `.afListSurface()` | a raised panel, an inset pane, a list on the window background |
| `.buttonStyle(.afPrimary / .afSecondary / .afQuiet / .afAccent)` | button weights; use one primary per screen |
| `AFTabBar`, `AFChip`, `AFSectionTitle`, `AFDivider`, `AFIconButton` | tabs, pills, headings, hairlines, icon buttons |
| `.afWindow(theme: .glow)`, `.afGlassCard()` | an optional violet look; status colours stay the same. `.afPrimary` stays amber, so use `.afAccent` for the primary button there |
| `Snapshot` | PNG of a window or view, drawn by the app itself, without Screen Recording permission |

The accent is not a status colour. It is close to the warning amber, so keep it for the primary button and the selected tab.

To save a picture of a view (call on the main actor):

```swift
let png = try Snapshot.png(of: PanelView(), size: Snapshot.standardSize)
try png.write(to: URL(fileURLWithPath: "panel.png"))
```

### Agent hand-off

This writes your prompt to a file, opens your terminal app (in a new tab or window, as that app decides) and runs your coding agent there with that prompt.

Copy the example settings and edit them:

```sh
mkdir -p ~/.config/af-ui
cp examples/config.example.json ~/.config/af-ui/config.json
```

```json
{
  "terminalApp": "/System/Applications/Utilities/Terminal.app",
  "agents": [
    { "id": "claude", "label": "Claude Code", "command": ["claude", "{{PROMPT}}"] },
    { "id": "example-agent", "label": "Example Agent", "command": ["example-agent", "--prompt", "{{PROMPT}}"] }
  ]
}
```

`terminalApp` is the app that opens the tab. `agents` lists the commands on offer, and the first is the default. `{{PROMPT}}` must appear once, as its own item. `example-agent` is made up, so replace or delete it. Set `AF_UI_CONFIG` to read a different file. A missing or invalid file is an error; there are no built-in agents.

```swift
let config = try HandoffConfig.load()
let request = TerminalHandoff.Request(
    app: "Example Panel",
    cwd: "/path/to/project",
    prompt: "The example.com check is failing. Find out why.",
    target: try config.defaultAgent(),
    supportDir: URL(fileURLWithPath: "/path/to/support-folder"))
let launched = try TerminalHandoff.launch(request, config: config)
print(launched.summary(confirmed: launched.confirm()))  // blocks, so call off the main thread
```

Set `AF_HANDOFF_DRY_RUN=1` in your app's environment to have the tab print the command without running it.

The agent runs with whatever permissions its own command gives it. Read the prompt your app builds, especially if any part of it comes from logs or other outside text.

### Upgrade box

`AFUpgradeWindow.show` opens a text box (Cmd+Return sends, Esc cancels). `AppUpgrade` wraps the typed request in instructions to change the app, test it, reinstall and relaunch it.

```swift
let spec = AppUpgradeSpec(
    app: "Example Panel", sourceDir: "/path/to/example-panel",
    install: "./install.sh", selftest: "swift test", relaunch: "quit and reopen Example Panel",
    supportDir: URL(fileURLWithPath: "/path/to/support-folder"))

AFUpgradeWindow.show(app: spec.app, send: { text in
    do {
        let launched = try AppUpgrade.launch(spec, text: text, config: HandoffConfig.load())
        return launched.summary(confirmed: launched.confirm())
    } catch {
        return "\(error)"
    }
})
```

`AppUpgrade.handleCLI(CommandLine.arguments, spec: spec)` adds `--upgrade "<text>"` and `--upgrade-prompt "<text>"` to your app. The second only prints the prompt.

### Repair ladder

`RepairLadder` decides what a "repair" button does next: stop if nothing is broken, run a quick fix you supplied, or hand over to an agent. You provide `look`, `fix` and `handoff` closures.

```swift
let findings = [RepairFinding(id: "web", severity: .broken, title: "web server down", quickFix: "restart web")]
print(RepairLadder.next(findings).label)  // quick fix: restart web (web server down)
```

## How it works

The components are plain SwiftUI styles and view modifiers. `Snapshot` asks AppKit to draw a view into a bitmap.

For a hand-off, `TerminalHandoff` writes the prompt under your support folder, writes a short launcher script under `~/.afui` and runs `open -a <terminalApp> <script>`. The script takes a lock, names the tab, writes a marker file in the support folder, changes directory and runs the agent. It also sets `CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1`, so Claude Code leaves the tab name alone. `confirm()` waits for the marker and opens the script once more if none appears after 20 seconds; the lock stops a second agent from starting.

## Test

From the repository root:

```sh
swift run afui-selftest
```

It exits 0 when every check passes. It draws views off screen and runs generated launcher scripts with `bash`; it does not open a window or a terminal.

## Uninstall

Remove the package from your dependencies. If you used the hand-off, also delete `~/.config/af-ui`, `~/.afui` and the support folders your app chose.

## Known gaps

- Opening a real terminal tab is not covered by the tests. Terminal behaviour differs between apps, including whether `.command` files are accepted and whether the tab title is kept.
- Launcher scripts, prompt files, markers and lock folders are never cleaned up. Prompt files contain your full prompt.
- The launcher ends by starting a `bash` login shell, and adds `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin` to `PATH`.
- The dry run still opens a terminal tab.
- Colours read back from a snapshot can differ from the palette values because of colour space conversion.
- Dark only. No light variant, and the UI text is English only.
- No versioned releases yet, and the API may change.

## Licence

Apache-2.0, see `LICENSE`. Copyright 2026 Alex Foster.
