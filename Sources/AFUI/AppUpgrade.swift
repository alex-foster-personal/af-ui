import AppKit
import Foundation
import SwiftUI

// "Upgrade this app": a text box where the user types a feature or a bug, and a coding agent is
// handed it in a terminal tab named "<App>: upgrade", started in the app's source directory,
// with instructions to implement it, test it, reinstall and relaunch the app.

public struct AppUpgradeSpec: Sendable {
    public var app: String
    /// The app's source directory. The agent starts here.
    public var sourceDir: String
    /// How to rebuild and reinstall, run from `sourceDir` (e.g. "./install.sh").
    public var install: String
    /// The app's own selftest, as a shell command.
    public var selftest: String
    /// How to quit the running copy and open the new one, and how to see that it is running.
    public var relaunch: String
    public var supportDir: URL

    public init(app: String, sourceDir: String, install: String, selftest: String, relaunch: String, supportDir: URL) {
        self.app = app; self.sourceDir = sourceDir; self.install = install
        self.selftest = selftest; self.relaunch = relaunch; self.supportDir = supportDir
    }
}

public enum AppUpgrade {
    public static let begin = "<<<USER-REQUEST"
    public static let end = "USER-REQUEST>>>"

    public static func tabTitle(app: String) -> String { "\(app): upgrade" }

    public static func prompt(_ spec: AppUpgradeSpec, request: String) -> String {
        """
        The user wants a change to \(spec.app), the Mac app whose source is this directory:
        \(spec.sourceDir)

        The request, verbatim, between the markers:
        \(begin)
        \(request.trimmingCharacters(in: .whitespacesAndNewlines))
        \(end)

        Do this, in order:
        1. Implement exactly what was asked, no more. If it is genuinely ambiguous, pick the most
           likely reading, say which one you picked, and carry on.
        2. Follow the repo's rules: read the nearest CLAUDE.md, AGENTS.md and README.md first.
           Do not stash, reset or rebase work that is not yours.
        3. Add or extend a test for the change, then run the app's tests and make them pass:
           \(spec.selftest)
        4. Rebuild and reinstall from this directory:  \(spec.install)
        5. Relaunch the app so the user gets the new copy: \(spec.relaunch)
           Then confirm the new copy is the one running (its process started after your install).
        6. Commit, push or open a pull request only as the repo's rules say. If they say nothing,
           leave the changes uncommitted.
        7. Report back in plain words: what changed, what you verified and how, and what you did
           not verify.
        """
    }

    public static func request(_ spec: AppUpgradeSpec, text: String, target: AgentTarget) -> TerminalHandoff.Request {
        TerminalHandoff.Request(app: spec.app, tabTitle: tabTitle(app: spec.app), cwd: spec.sourceDir,
                            prompt: prompt(spec, request: text), target: target, supportDir: spec.supportDir,
                            filePrefix: "upgrade")
    }

    /// Throws on an empty request. `target` defaults to the first agent in the config.
    @discardableResult
    public static func launch(_ spec: AppUpgradeSpec, text: String, config: HandoffConfig,
                              target: AgentTarget? = nil) throws -> TerminalHandoff.Launched {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TerminalHandoff.Failure("the upgrade request is empty; type what you want changed")
        }
        let agent = try target ?? config.defaultAgent()
        return try TerminalHandoff.launch(request(spec, text: text, target: agent), config: config)
    }

    /// Command line versions, `--upgrade "<text>"` and `--upgrade-prompt "<text>"`, for an app to
    /// call from its own main. Returns nil when neither flag is present. `--upgrade-prompt`
    /// prints the prompt and needs no config. `--upgrade` returns 0 once the script has run,
    /// 1 if it never did, 2 for bad input or config.
    public static func handleCLI(_ args: [String], spec: AppUpgradeSpec,
                                 env: [String: String] = ProcessInfo.processInfo.environment) -> Int32? {
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag) else { return nil }
            return i + 1 < args.count ? args[i + 1] : ""
        }
        if let text = value("--upgrade-prompt") {
            print(prompt(spec, request: text))
            return 0
        }
        guard let text = value("--upgrade") else { return nil }
        do {
            let launched = try launch(spec, text: text, config: HandoffConfig.load(env: env))
            let ran = launched.confirm()
            print(launched.summary(confirmed: ran))
            return ran ? 0 : 1
        } catch {
            FileHandle.standardError.write(Data("[ERROR] \(error)\n".utf8))
            return 2
        }
    }
}

// MARK: - the text box

/// The "Upgrade this app" box: multi-line, focused on open, Cmd+Return sends, Esc cancels.
public struct AFUpgradeBox: View {
    let app: String
    let onSend: (String) -> Void
    let onCancel: () -> Void
    let theme: AFTheme
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    public init(app: String, theme: AFTheme = .standard,
                onSend: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.app = app; self.theme = theme; self.onSend = onSend; self.onCancel = onCancel
    }

    private var isGlow: Bool { theme == .glow }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Upgrade \(app)").font(.headline)
            Text("Describe the feature or fix. An agent implements it in the app's source, runs the selftest, reinstalls and relaunches \(app), in a terminal tab \"\(AppUpgrade.tabTitle(app: app))\".")
                .font(.caption).foregroundStyle(Palette.muted.color)
            TextEditor(text: $text)
                .font(.system(size: 13))
                .focused($focused)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(isGlow ? AFGlass.well : Palette.surface.color)
                .clipShape(RoundedRectangle(cornerRadius: isGlow ? 10 : 6))
                .overlay(RoundedRectangle(cornerRadius: isGlow ? 10 : 6).strokeBorder(isGlow ? AFGlass.stroke : .clear))
            HStack {
                Text("Cmd+Return sends, Esc cancels").font(.caption).foregroundStyle(Palette.muted.color)
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction).buttonStyle(.afSecondary)
                Button("Send to agent") { onSend(text) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .modifier(UpgradeSendStyle(theme: theme))
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 520)
        .afWindow(theme: theme)
        .onAppear { focused = true }
    }
}

/// `.afPrimary` in `.standard` (unchanged), the accent gradient in `.glow`.
private struct UpgradeSendStyle: ViewModifier {
    let theme: AFTheme
    func body(content: Content) -> some View {
        if theme == .glow { content.buttonStyle(.afAccent) } else { content.buttonStyle(.afPrimary) }
    }
}

/// Shows the box in its own small window, so AppKit-only apps and SwiftUI apps open it the same
/// way. `send` runs off the main thread with the typed text and returns the status line to show;
/// the window closes as soon as Send is pressed.
@MainActor
public enum AFUpgradeWindow {
    private static var window: NSWindow?

    public static func show(app: String, theme: AFTheme = .standard, send: @escaping @Sendable (String) -> String,
                            status: @escaping @MainActor (String) -> Void = { _ in }) {
        window?.close()
        let close: @MainActor () -> Void = { window?.close(); window = nil }
        let box = AFUpgradeBox(app: app, theme: theme, onSend: { text in
            close()
            status("opening a terminal tab \"\(AppUpgrade.tabTitle(app: app))\"...")
            Task { status(await Task.detached { send(text) }.value) }
        }, onCancel: { close() })
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Upgrade \(app)"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: box)
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
}
