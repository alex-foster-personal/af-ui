import Foundation

// The "Ask agent to fix" handoff: write the prompt to a file, write a launcher script, open it
// in the configured terminal with a title that names the app, and check that it ran.
//
// - `open` exiting 0 only shows that a request was sent. The script writes a marker file before
//   anything else can fail, and `Launched.confirm()` waits for that file.
// - Some terminals run a `.command` file by typing its path into a shell, where stray input can
//   mangle it. So the launcher has a short path, and it is opened once more if no marker appears.
//   The script takes an atomic `mkdir` lock first, so a retry cannot start a second agent.
// - The prompt travels through a file, because a long markdown brief is hard to quote safely.
// - With AF_HANDOFF_DRY_RUN=1 the script prints the command instead of running it, and the
//   terminal is opened in the background.

/// One coding agent: a command line with `{{PROMPT}}` where the brief goes.
public struct AgentTarget: Identifiable, Hashable, Sendable {
    /// Replaced by `"$(cat <prompt file>)"`.
    public static let promptToken = "{{PROMPT}}"

    public let id: String
    public let label: String
    public let argv: [String]

    public init(id: String, label: String, argv: [String]) {
        self.id = id; self.label = label; self.argv = argv
    }

    /// The program the command starts. The script checks it exists before running it.
    public var program: String { argv.first ?? "" }

    public func commandLine(promptPath: String) -> String {
        argv.map { $0 == Self.promptToken ? "\"$(cat \(TerminalHandoff.shellQuote(promptPath)))\"" : TerminalHandoff.shellQuote($0) }
            .joined(separator: " ")
    }
}

public enum TerminalHandoff {
    public static let dryRunEnv = "AF_HANDOFF_DRY_RUN"

    public struct Failure: Error, CustomStringConvertible, Sendable {
        public let description: String
        public init(_ description: String) { self.description = description }
    }

    /// One handoff. `app` names the tab ("Example Panel: fix") and the script's banner.
    public struct Request: Sendable {
        public var app: String
        public var tabTitle: String
        /// The directory the agent starts in.
        public var cwd: String
        public var prompt: String
        public var target: AgentTarget
        /// Where the prompt and marker files are written.
        public var supportDir: URL
        /// Files are named `<filePrefix>-<target>-<stamp>`.
        public var filePrefix: String

        public init(app: String, tabTitle: String? = nil, cwd: String, prompt: String, target: AgentTarget,
                    supportDir: URL, filePrefix: String = "fix") {
            self.app = app; self.tabTitle = tabTitle ?? TerminalHandoff.tabTitle(app: app)
            self.cwd = cwd; self.prompt = prompt; self.target = target
            self.supportDir = supportDir; self.filePrefix = filePrefix
        }
    }

    public struct Launched: Sendable {
        public let script: URL
        public let prompt: URL
        public let marker: URL
        public let tabTitle: String
        public let dryRun: Bool
        public let target: AgentTarget
        let openArguments: [String]

        /// Waits for the script's marker, which exists only once the terminal has run it. If no
        /// marker appears by `retryAfter`, the script is opened once more. Blocking: call it off
        /// the main thread.
        public func confirm(timeout: TimeInterval = 60, retryAfter: TimeInterval = 20) -> Bool {
            let start = Date()
            var retried = false
            while Date().timeIntervalSince(start) < timeout {
                if FileManager.default.fileExists(atPath: marker.path) { return true }
                if !retried, Date().timeIntervalSince(start) >= retryAfter {
                    retried = true
                    NSLog("%@", "[WARN] \(tabTitle): no launch marker after \(Int(retryAfter))s, opening the launcher once more")
                    try? TerminalHandoff.open(openArguments)
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            return FileManager.default.fileExists(atPath: marker.path)
        }

        /// One line for a status bar or a CLI, after `confirm`.
        public func summary(confirmed: Bool) -> String {
            let what = dryRun ? "dry run (no agent)" : target.label
            return confirmed
                ? "[OK] terminal tab \"\(tabTitle)\" is running \(what); proof: \(marker.path)"
                : "[ERROR] the terminal was asked to open \"\(tabTitle)\" but the script never ran (no \(marker.lastPathComponent)); the prompt is at \(prompt.path)"
        }
    }

    public static func tabTitle(app: String) -> String { "\(app): fix" }

    public static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    public static func isDryRun(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let v = env[dryRunEnv]?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return !v.isEmpty && v != "0" && v != "false"
    }

    /// Drops control characters: a stray BEL or ESC in an app name would end the title escape
    /// early, and a newline would end a shell comment.
    static func cleanTitle(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 0x20 && !(0x7F...0x9F).contains($0.value) }))
    }

    /// What goes in the prompt file. The prompt becomes one argument of the agent's command, so
    /// one that starts with a dash would be read as an option; a leading newline prevents that.
    public static func promptFileText(_ prompt: String) -> String {
        prompt.utf8.first == UInt8(ascii: "-") ? "\n" + prompt : prompt
    }

    /// The launcher script. Every value that comes from outside is shell-quoted.
    public static func scriptText(_ r: Request, promptPath: String, markerPath: String, dryRun: Bool) -> String {
        let lock = shellQuote(markerPath + ".lock")
        let t = r.target
        let command = t.commandLine(promptPath: promptPath)
        let run = dryRun
            ? """
            echo "[dry-run] \(dryRunEnv) is set, so no agent starts. Would run:"
            echo \(shellQuote(command))
            echo \(shellQuote("[dry-run] the prompt is at \(promptPath)"))
            exec /bin/bash -l
            """
            : """
            echo \(shellQuote("== \(r.app) -> \(t.label) =="))
            \(command)
            status=$?
            echo
            echo "== agent finished (exit $status). This tab stays open. =="
            exec /bin/bash -l
            """
        return """
        #!/bin/bash
        # Written by \(cleanTitle(r.app)). Safe to delete.
        mkdir \(lock) 2>/dev/null || { echo "[OK] this handoff is already running in another tab"; exit 0; }
        \(titleEscape(r.tabTitle))
        echo "launched pid=$$ at $(date -u +%Y-%m-%dT%H:%M:%SZ) dry_run=\(dryRun)" > \(shellQuote(markerPath))
        export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
        export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1
        cd \(shellQuote(r.cwd)) || { echo \(shellQuote("[ERROR] cannot cd to \(r.cwd)")); exec /bin/bash -l; }
        command -v \(shellQuote(t.program)) >/dev/null || {
          echo \(shellQuote("[ERROR] \(t.program) is not on PATH, so \(t.label) cannot run."))
          echo \(shellQuote("        The prompt is still readable at \(promptPath)"))
          exec /bin/bash -l
        }
        \(run)
        """
    }

    /// Writes prompt and script and opens the script in the configured terminal. Throws when that
    /// app is missing or `open` refuses. Call `confirm()` on the result to check that it ran.
    @discardableResult
    public static func launch(_ r: Request, config: HandoffConfig,
                              env: [String: String] = ProcessInfo.processInfo.environment) throws -> Launched {
        try requireTerminal(config)
        let dryRun = isDryRun(env)
        try FileManager.default.createDirectory(at: r.supportDir, withIntermediateDirectories: true)
        let id = String(UUID().uuidString.prefix(8).lowercased())
        let base = "\(r.filePrefix)-\(r.target.id)-\(stampFormatter.string(from: Date()))-\(id)"
        let prompt = r.supportDir.appendingPathComponent("\(base).md")
        let marker = r.supportDir.appendingPathComponent("\(base).launched")
        try FileManager.default.createDirectory(at: launcherDir, withIntermediateDirectories: true)
        let script = launcherDir.appendingPathComponent("\(id).command")
        try writePrivate(promptFileText(r.prompt), to: prompt, mode: 0o600)
        try writePrivate(scriptText(r, promptPath: prompt.path, markerPath: marker.path, dryRun: dryRun), to: script, mode: 0o700)
        // A dry run stays in the background (-g) so it does not take the keyboard.
        let args = (dryRun ? ["-g"] : []) + ["-a", config.terminalApp, script.path]
        try open(args)
        return Launched(script: script, prompt: prompt, marker: marker, tabTitle: r.tabTitle, dryRun: dryRun,
                        target: r.target, openArguments: args)
    }

    /// A prompt can hold private text, so the file is readable by this user only from the moment it exists.
    public static func writePrivate(_ text: String, to url: URL, mode: Int) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: mode]) else {
            throw Failure("cannot write \(url.path)")
        }
    }

    /// Short on purpose: a terminal may type this path into a shell.
    public static var launcherDir: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".afui") }

    /// Opens any script in the configured terminal (a log viewer, say). The script should print
    /// its own title escape; `titleEscape` gives the line.
    public static func openInTerminal(_ script: URL, config: HandoffConfig, background: Bool = false) throws {
        try requireTerminal(config)
        try open((background ? ["-g"] : []) + ["-a", config.terminalApp, script.path])
    }

    static func requireTerminal(_ config: HandoffConfig) throws {
        guard FileManager.default.fileExists(atPath: config.terminalApp) else {
            throw Failure("the terminal app \(config.terminalApp) does not exist; fix \"terminalApp\" in the config file")
        }
    }

    /// The shell line that names the current tab.
    public static func titleEscape(_ title: String) -> String { "printf '\\033]0;%s\\007' \(shellQuote(cleanTitle(title)))" }

    /// `open` rather than NSWorkspace's async open: it exits non-zero on failure, and a CLI
    /// caller would otherwise exit before the open had happened.
    static func open(_ arguments: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = arguments
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw Failure("open \(arguments.joined(separator: " ")) exited \(p.terminationStatus)")
        }
    }

    static var stampFormatter: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withYear, .withMonth, .withDay, .withTime]
        return f
    }
}
