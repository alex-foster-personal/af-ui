import AFUI
import AppKit
import SwiftUI

// Headless checks: no window is shown and no terminal is opened. Exit 0 all passed, 1 any failed.
// Run from the package root, so the example config can be read.
var passed = 0, failed = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    if ok { passed += 1; print("[OK] \(name)") } else { failed += 1; print("[FAIL] \(name) \(detail)") }
}
func near(_ a: UInt32, _ b: UInt32, _ tol: Int = 3) -> Bool {
    [16, 8, 0].allSatisfy { abs(Int((a >> $0) & 0xFF) - Int((b >> $0) & 0xFF)) <= tol }
}

// The palette is pinned: a restyle is a deliberate edit here and in Palette.swift together.
let pinned: [(String, Palette.Swatch, UInt32)] = [
    ("bg", Palette.bg, 0x0B0D11), ("surface", Palette.surface, 0x121720), ("border", Palette.border, 0x1C222C),
    ("fg", Palette.fg, 0xE6E9EF), ("muted", Palette.muted, 0x9AA4B2), ("accent", Palette.accent, 0xFFB43A),
    ("danger", Palette.danger, 0xFF5A5A), ("warn", Palette.warn, 0xE8A13A),
]
for (name, swatch, want) in pinned {
    check("palette \(name) is pinned", swatch.hex == want, String(format: "got %06X want %06X", swatch.hex, want))
}

// Text has to be readable on every surface it is drawn on (WCAG AA, 4.5:1).
let pairs: [(String, Palette.Swatch, Palette.Swatch)] = [
    ("fg on bg", Palette.fg, Palette.bg), ("fg on surface", Palette.fg, Palette.surface),
    ("muted on bg", Palette.muted, Palette.bg), ("muted on surface", Palette.muted, Palette.surface),
    ("onAccent on accent", Palette.onAccent, Palette.accent),
]
for (name, a, b) in pairs {
    let ratio = Palette.contrast(a, b)
    check("contrast \(name) >= 4.5", ratio >= 4.5, String(format: "got %.2f", ratio))
}
// Mutation control: the contrast function must be able to fail.
check("contrast control: border on bg is NOT readable", Palette.contrast(Palette.border, Palette.bg) < 4.5)

// How many pixels of a snapshot satisfy `match`, given 0 to 255 channels.
func count(_ png: Data?, _ match: (Int, Int, Int) -> Bool) -> Int {
    guard let png, let rep = NSBitmapImageRep(data: png) else { return 0 }
    var n = 0
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if match(Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255)) { n += 1 }
        }
    }
    return n
}
func amber(_ r: Int, _ g: Int, _ b: Int) -> Bool { r - b > 60 && r > g }
func violet(_ r: Int, _ g: Int, _ b: Int) -> Bool { b - g > 60 }

// Status colours must be told apart from each other at a glance.
check("ok and danger differ in luminance", abs(Palette.luminance(Palette.ok) - Palette.luminance(Palette.danger)) > 0.15)

MainActor.assumeIsolated {
    _ = NSApplication.shared
    do {
        // A window root photographs as the palette background...
        let plain = try Snapshot.png(of: Color.clear.afWindow(), size: CGSize(width: 80, height: 60))
        let corner = Snapshot.pixel(plain, fx: 0.1, fy: 0.1)
        check("snapshot of afWindow is the bg colour", corner.map { near($0, Palette.bg.hex, 8) } ?? false,
              String(format: "got %06X", corner ?? 0))
        // ...and a primary button photographs as the accent, so the style really draws. Colours can
        // shift between specified and captured, so compare with a capture of the flat accent.
        let flat = try Snapshot.png(of: Palette.accent.color, size: CGSize(width: 120, height: 40))
        let accent = Snapshot.pixel(flat, fx: 0.5, fy: 0.25) ?? 0
        let button = Button("Go") {}.buttonStyle(.afPrimary).frame(width: 120, height: 40)
        let shot = try Snapshot.png(of: button.afWindow(), size: CGSize(width: 120, height: 40))
        let mid = Snapshot.pixel(shot, fx: 0.5, fy: 0.25)
        check("snapshot of a primary button shows the accent", mid.map { near($0, accent) } ?? false,
              String(format: "got %06X", mid ?? 0))
        // Mutation control: a secondary button must NOT be the accent.
        let quiet = try Snapshot.png(of: Button("Go") {}.buttonStyle(.afSecondary).frame(width: 120, height: 40).afWindow(),
                                     size: CGSize(width: 120, height: 40))
        let q = Snapshot.pixel(quiet, fx: 0.5, fy: 0.25)
        check("snapshot control: a secondary button is not the accent", q.map { !near($0, accent, 30) } ?? false)
    } catch {
        check("snapshot renders", false, "\(error)")
    }
}

// --- config (HandoffConfig.swift) ---
func parseError(_ json: String) -> String? {
    do { _ = try HandoffConfig.parse(Data(json.utf8), source: "test.json"); return nil } catch { return "\(error)" }
}
func agentsJSON(_ agents: String) -> String { "{\"terminalApp\": \"/Applications/Example.app\", \"agents\": [\(agents)]}" }
let example = try? HandoffConfig.load(env: [HandoffConfig.pathEnv: "examples/config.example.json"])
check("the example config loads", example?.agents.map(\.id) == ["claude", "example-agent"])
let absent = "/nonexistent/af-ui.json"
do {
    _ = try HandoffConfig.load(env: [HandoffConfig.pathEnv: absent])
    check("a missing config is an error", false)
} catch {
    check("a missing config is an error that names the path", "\(error)".contains(absent), "\(error)")
}
check("a config without agents is refused", parseError(agentsJSON("")) != nil)
check("a relative terminalApp is refused",
      parseError("{\"terminalApp\": \"Example.app\", \"agents\": [{\"id\":\"a\",\"label\":\"A\",\"command\":[\"a\",\"{{PROMPT}}\"]}]}") != nil)
check("a command without {{PROMPT}} is refused", parseError(agentsJSON("{\"id\":\"a\",\"label\":\"A\",\"command\":[\"a\"]}")) != nil)
check("a second {{PROMPT}} inside another item is refused",
      parseError(agentsJSON("{\"id\":\"a\",\"label\":\"A\",\"command\":[\"a\",\"--x={{PROMPT}}\",\"{{PROMPT}}\"]}")) != nil)
check("an id that could leave the support folder is refused",
      parseError(agentsJSON("{\"id\":\"../a\",\"label\":\"A\",\"command\":[\"a\",\"{{PROMPT}}\"]}")) != nil)
let twice = "{\"id\":\"a\",\"label\":\"A\",\"command\":[\"a\",\"{{PROMPT}}\"]}"
check("a repeated id is refused", parseError(agentsJSON("\(twice),\(twice)")) != nil)
check("control: a single good agent is accepted", parseError(agentsJSON(twice)) == nil)

// --- terminal handoff (AgentHandoff.swift) ---
let target = AgentTarget(id: "example", label: "Example Agent", argv: ["example-agent", AgentTarget.promptToken])
func request(app: String = "Example Panel", cwd: String = "/tmp/it's here", target t: AgentTarget = target) -> TerminalHandoff.Request {
    TerminalHandoff.Request(app: app, cwd: cwd, prompt: "p", target: t, supportDir: URL(fileURLWithPath: "/tmp"))
}
let req = request()
let live = TerminalHandoff.scriptText(req, promptPath: "/tmp/a b/p.md", markerPath: "/tmp/m.launched", dryRun: false)
let dry = TerminalHandoff.scriptText(req, promptPath: "/tmp/a b/p.md", markerPath: "/tmp/m.launched", dryRun: true)
let liveLines = live.split(separator: "\n").map(String.init)
check("handoff tab title defaults to '<app>: fix'", req.tabTitle == "Example Panel: fix")
check("handoff takes its lock first", liveLines.dropFirst(2).first?.hasPrefix("mkdir '/tmp/m.launched.lock' ") ?? false)
check("handoff sets the tab title before the agent can start",
      liveLines.dropFirst(3).first == "printf '\\033]0;%s\\007' 'Example Panel: fix'", liveLines.dropFirst(3).first ?? "")
check("handoff writes its marker before cd or the program check can fail",
      (live.range(of: "> '/tmp/m.launched'")?.lowerBound).map { $0 < live.range(of: "cd '")!.lowerBound } ?? false)
check("handoff passes the prompt from a file",
      live.contains("\n'example-agent' \"$(cat '/tmp/a b/p.md')\"\n"))
check("handoff quotes a path with an apostrophe", live.contains("cd '/tmp/it'\\''s here'"))
check("dry run never executes the agent command", !dry.split(separator: "\n").contains { $0.hasPrefix("'example-agent' ") })
check("dry run says what it would have run", dry.contains("[dry-run]") && dry.hasSuffix("exec /bin/bash -l"))
check("dry run env parsing", TerminalHandoff.isDryRun([TerminalHandoff.dryRunEnv: "1"]) && !TerminalHandoff.isDryRun([:])
      && !TerminalHandoff.isDryRun([TerminalHandoff.dryRunEnv: "0"]))
let ctl = TerminalHandoff.scriptText(request(app: "A\u{07}B\u{1B}C\nD\u{9C}E"), promptPath: "/p", markerPath: "/m", dryRun: true)
check("control characters cannot break the title or the comment", ctl.contains("'ABCDE: fix'") && ctl.contains("# Written by ABCDE."))

// Run generated scripts for real, with the closing login shells swapped for `exit`.
func runScript(_ text: String) -> String {
    let p = Process(); let out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = ["-c", text.replacingOccurrences(of: "exec /bin/bash -l", with: "exit 0")]
    p.standardOutput = out; p.standardError = out
    do { try p.run() } catch { return "\(error)" }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
let scratch = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("afui-selftest-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
let promptFile = scratch.appendingPathComponent("p.md").path
try! "hello from the prompt file".write(toFile: promptFile, atomically: true, encoding: .utf8)
func run(_ r: TerminalHandoff.Request, marker: String, dryRun: Bool = false) -> String {
    runScript(TerminalHandoff.scriptText(r, promptPath: promptFile, markerPath: scratch.appendingPathComponent(marker).path, dryRun: dryRun))
}
let shell = AgentTarget(id: "sh", label: "Shell", argv: ["/bin/sh", "-c", "echo \"got: $1\"; exit 7", "sh", AgentTarget.promptToken])
let first = run(request(cwd: scratch.path, target: shell), marker: "one")
let privateFile = scratch.appendingPathComponent("private.md")
try! TerminalHandoff.writePrivate("secret", to: privateFile, mode: 0o600)
check("a prompt file is readable by this user only",
      try! FileManager.default.attributesOfItem(atPath: privateFile.path)[.posixPermissions] as? Int == 0o600)
check("a live script hands the prompt to the program", first.contains("got: hello from the prompt file"), first)
check("a live script reports the program's exit status", first.contains("agent finished (exit 7)"), first)
let second = run(request(cwd: scratch.path, target: shell), marker: "one")
check("a live script leaves its marker", FileManager.default.fileExists(atPath: scratch.appendingPathComponent("one").path))
check("the lock stops a second run of the same handoff", second.contains("already running") && !second.contains("got:"), second)
let injected = scratch.appendingPathComponent("injected").path
let hostile = AgentTarget(id: "x", label: "$(touch '\(injected)')", argv: ["no-such-program-af-ui", AgentTarget.promptToken])
let missing = run(request(app: "`touch '\(injected)'`", cwd: scratch.path, target: hostile), marker: "two")
check("a missing program is reported", missing.contains("is not on PATH"), missing)
_ = run(request(app: "$(touch '\(injected)')", cwd: "/nonexistent/$(touch '\(injected)')", target: shell), marker: "three")
// A program that exists, so the banner and the dry run branch are both reached.
let loud = AgentTarget(id: "l", label: "$(touch '\(injected)')", argv: shell.argv)
let banner = run(request(app: "`touch '\(injected)'`", cwd: scratch.path, target: loud), marker: "four")
let rehearsal = run(request(app: "$(touch '\(injected)')", cwd: scratch.path, target: loud), marker: "five", dryRun: true)
check("the banner prints a hostile name as text", banner.contains("== `touch '") && banner.contains("got:"), banner)
check("a dry run prints the command and starts nothing",
      rehearsal.contains("[dry-run]") && !rehearsal.contains("got: hello") && !rehearsal.contains("agent finished"), rehearsal)
check("names, labels and paths are never executed", !FileManager.default.fileExists(atPath: injected))

// A prompt that looks like an option must reach the agent as plain text.
try! TerminalHandoff.promptFileText("--danger").write(toFile: promptFile, atomically: true, encoding: .utf8)
let optionLike = AgentTarget(id: "o", label: "Shell",
                             argv: ["/bin/sh", "-c", "case \"$1\" in -*) echo option;; *) echo text;; esac", "sh", AgentTarget.promptToken])
let dashed = run(request(cwd: scratch.path, target: optionLike), marker: "six")
check("a prompt starting with a dash is not passed as an option", dashed.contains("\ntext\n"), dashed)
check("other prompts are written unchanged", TerminalHandoff.promptFileText("fix - this") == "fix - this")

// A missing terminal app is refused before anything is written.
let noTerminal = HandoffConfig(terminalApp: "/nonexistent/Terminal.app", agents: [target])
let unused = scratch.appendingPathComponent("unused")
let refused = TerminalHandoff.Request(app: "Example Panel", cwd: "/", prompt: "p", target: target, supportDir: unused)
check("a missing terminal app is an error and writes nothing",
      (try? TerminalHandoff.launch(refused, config: noTerminal)) == nil && !FileManager.default.fileExists(atPath: unused.path))

// --- repair ladder (RepairLadder.swift) ---
let fixable = RepairFinding(id: "a", severity: .broken, title: "a broke", quickFix: "restart a")
let bare = RepairFinding(id: "b", severity: .broken, title: "b broke")
let amber = RepairFinding(id: "c", severity: .degraded, title: "c slow", quickFix: "restart c")
check("ladder: clean does nothing", RepairLadder.next([]) == .nothingToDo("nothing broken, nothing degraded"))
check("ladder: degraded alone never launches an agent or a fix", {
    if case .nothingToDo = RepairLadder.next([amber]) { return true }; return false }())
check("ladder: a broken finding with a quick fix tries it first", RepairLadder.next([bare, fixable]) == .quickFix(fixable))
check("ladder: a tried quick fix is never offered again", {
    if case .askAgent = RepairLadder.next([fixable], tried: ["a"]) { return true }; return false }())
check("ladder: broken with no quick fix escalates", {
    if case .askAgent = RepairLadder.next([bare]) { return true }; return false }())
check("ladder: maxRungs reached escalates rather than looping", {
    let f2 = RepairFinding(id: "d", severity: .broken, title: "d", quickFix: "x")
    if case .askAgent = RepairLadder.next([f2], tried: ["a", "b"], maxRungs: 2) { return true }; return false }())
check("ladder: could not look stops at cannotLook", RepairLadder.next(nil, error: "e") == .cannotLook("e"))
check("report exit codes 0/1/3/2", RepairLadder.exitCode([]) == 0 && RepairLadder.exitCode([bare, amber]) == 1
      && RepairLadder.exitCode([amber]) == 3 && RepairLadder.exitCode(nil) == 2)
// Driving the ladder: a fix that works ends clean, with no handoff.
var world: [RepairFinding] = [fixable]
let healed = RepairLadder.run(askAgent: true, look: { .success(world) }, fix: { _ in world = []; return "ok" },
                             handoff: { _, _ in throw TerminalHandoff.Failure("must not hand off") })
check("ladder run: a working quick fix ends clean with no handoff", healed.exitCode == 0 && healed.launched == nil, "\(healed.lines)")
let stopped = RepairLadder.run(askAgent: false, look: { .success([bare]) }, fix: { _ in "" },
                              handoff: { _, _ in throw TerminalHandoff.Failure("must not hand off") })
check("ladder run: askAgent false stops before the handoff with exit 1", stopped.exitCode == 1
      && stopped.lines.last == "[OK] stopping before the handoff")

// --- Upgrade this app (AppUpgrade.swift) ---
let spec = AppUpgradeSpec(app: "Example Panel", sourceDir: "/tmp/example-panel", install: "./install.sh",
                          selftest: "./bin --selftest", relaunch: "quit, then open the new Example Panel.app",
                          supportDir: URL(fileURLWithPath: "/tmp"))
let ask = "add a dark mode toggle\nand fix the crash"
let up = AppUpgrade.prompt(spec, request: ask)
check("upgrade prompt carries the user's text exactly once, verbatim", up.components(separatedBy: ask).count - 1 == 1)
check("upgrade prompt delimits the text", up.contains("\(AppUpgrade.begin)\n\(ask)\n\(AppUpgrade.end)"))
check("upgrade prompt names the source dir, install, selftest and relaunch",
      up.contains("/tmp/example-panel") && up.contains("./install.sh") && up.contains("./bin --selftest")
      && up.contains("Relaunch the app") && up.contains("quit, then open the new Example Panel.app"))
let upReq = AppUpgrade.request(spec, text: ask, target: target)
check("upgrade starts the agent in the app's source dir, in a tab '<App>: upgrade'",
      upReq.cwd == "/tmp/example-panel" && upReq.tabTitle == "Example Panel: upgrade" && upReq.filePrefix == "upgrade")
// An empty request must never reach the terminal.
do {
    _ = try AppUpgrade.launch(spec, text: "  \n ", config: noTerminal)
    check("an empty upgrade request is refused", false)
} catch {
    check("an empty upgrade request is refused", "\(error)".contains("empty"), "\(error)")
}
check("--upgrade-prompt needs no config and other flags are ignored",
      AppUpgrade.handleCLI(["x", "--upgrade-prompt", "hi"], spec: spec, env: [HandoffConfig.pathEnv: absent]) == 0
      && AppUpgrade.handleCLI(["x", "--report"], spec: spec) == nil)
check("--upgrade without a config exits 2",
      AppUpgrade.handleCLI(["x", "--upgrade", "hi"], spec: spec, env: [HandoffConfig.pathEnv: absent]) == 2)
MainActor.assumeIsolated {
    @MainActor func box(_ theme: AFTheme) -> Data? {
        try? Snapshot.png(of: AFUpgradeBox(app: "Example Panel", theme: theme, onSend: { _ in }, onCancel: {}),
                          size: CGSize(width: 520, height: 300))
    }
    let std = box(.standard), glow = box(.glow)
    check("the upgrade box draws an amber send button", count(std, amber) > 100)
    check("the glow upgrade box draws no amber", glow != nil && count(glow, amber) == 0)
}

// --- themes (Theme.swift): glow is opt-in ---
check("standard theme is the amber palette", AFTheme.standard.accent == Palette.accent
      && AFTheme.standard.background == Palette.bg && AFTheme.standard.onAccent == Palette.onAccent
      && AFTheme.standard.gridOpacity == 0)
check("glow accent is #A78BFA to #6366F1 on #08080C", AFTheme.glow.accent.hex == 0xA78BFA
      && AFTheme.glow.accentEnd.hex == 0x6366F1 && AFTheme.glow.background.hex == 0x08080C)
check("glow grid is 40pt white at 3%", AFTheme.gridSpacing == 40 && AFTheme.glow.gridOpacity == 0.03)
check("no theme accent is a status colour", AFTheme.allCases.allSatisfy { t in
    ![Palette.ok, Palette.warn, Palette.danger, Palette.stale].contains(t.accent) })
MainActor.assumeIsolated {
    let plain = try? Snapshot.png(of: Text("x").padding().afWindow(), size: CGSize(width: 80, height: 40))
    let std = try? Snapshot.png(of: Text("x").padding().afWindow(theme: .standard), size: CGSize(width: 80, height: 40))
    check("afWindow(theme: .standard) renders byte-identical to afWindow()", plain != nil && plain == std)
    let glow = try? Snapshot.png(of: Button("Go") {}.buttonStyle(.afAccent).frame(maxWidth: .infinity, maxHeight: .infinity).afWindow(theme: .glow),
                                 size: CGSize(width: 160, height: 80))
    // Bottom left is outside the radial wash and between grid lines.
    let edge = glow.flatMap { Snapshot.pixel($0, fx: 0.02, fy: 0.95) }
    check("the glow window has its own background", edge.map { near($0, AFTheme.glow.background.hex, 8) } ?? false,
          String(format: "got %06X", edge ?? 0))
    check("the glow accent button is violet", count(glow, violet) > 100 && count(glow, amber) == 0)
    let tabs = AFTabBar(selection: .constant(0), items: [.init(0, "Status", symbol: "gauge")]).padding()
    let tabsStd = try? Snapshot.png(of: tabs.afWindow(), size: CGSize(width: 160, height: 60))
    let tabsGlow = try? Snapshot.png(of: tabs.afWindow(theme: .glow), size: CGSize(width: 160, height: 60))
    check("the selected tab is amber in standard", count(tabsStd, amber) > 0)
    check("the selected tab is violet in glow", count(tabsGlow, violet) > 0 && count(tabsGlow, amber) == 0)
}

try? FileManager.default.removeItem(at: scratch)
print("---\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
