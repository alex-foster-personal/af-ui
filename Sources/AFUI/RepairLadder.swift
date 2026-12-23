import Foundation

// A decision ladder for a panel's "repair" button: judge, try the known safe fixes, then hand
// what is left to a coding agent, stopping as soon as nothing is broken.
//
// - Nothing broken: no fix runs and no agent starts, even if something is degraded.
// - A broken finding with no quick fix escalates. The ladder never invents a fix.
// - A quick fix that already ran is not offered again, and at most `maxRungs` run.
// - If the panel could not look at all, it stops with exit 2 and starts no agent.
//
// `next` is pure, so the whole ladder can be tested with made-up findings.

public struct RepairFinding: Equatable, Sendable {
    public enum Severity: String, Sendable { case broken, degraded }

    public let id: String
    public let severity: Severity
    public let title: String
    public let detail: String
    /// The safe repair's label (for example a button the panel already has), or nil when none is safe.
    public let quickFix: String?

    public init(id: String, severity: Severity, title: String, detail: String = "", quickFix: String? = nil) {
        self.id = id; self.severity = severity; self.title = title; self.detail = detail; self.quickFix = quickFix
    }
}

public enum RepairStep: Equatable, Sendable {
    case cannotLook(String)
    case nothingToDo(String)
    case quickFix(RepairFinding)
    case askAgent(String)

    public var label: String {
        switch self {
        case .cannotLook(let why): return "cannot look: \(why)"
        case .nothingToDo(let why): return why
        case .quickFix(let f): return "quick fix: \(f.quickFix ?? "-") (\(f.title))"
        case .askAgent(let why): return "ask agent: \(why)"
        }
    }
}

public enum RepairLadder {
    public static let defaultMaxRungs = 2

    /// `findings == nil` means the panel could not look.
    public static func next(_ findings: [RepairFinding]?, error: String? = nil,
                            tried: Set<String> = [], maxRungs: Int = defaultMaxRungs) -> RepairStep {
        guard let findings else { return .cannotLook(error ?? "nothing could be read") }
        let broken = findings.filter { $0.severity == .broken }
        let degraded = findings.count - broken.count
        if broken.isEmpty {
            return .nothingToDo(degraded == 0
                ? "nothing broken, nothing degraded"
                : "nothing broken; \(degraded) degraded, which never launches an agent")
        }
        if tried.count < maxRungs, let fix = broken.first(where: { $0.quickFix != nil && !tried.contains($0.id) }) {
            return .quickFix(fix)
        }
        if tried.count >= maxRungs {
            return .askAgent("\(tried.count) quick fix(es) ran and \(broken.count) finding(s) are still broken")
        }
        return .askAgent("\(broken.count) broken, none with a safe quick fix left")
    }

    /// Report exit codes: 0 clean, 1 broken, 3 degraded, 2 cannot look.
    public static func exitCode(_ findings: [RepairFinding]?) -> Int32 {
        guard let findings else { return 2 }
        if findings.contains(where: { $0.severity == .broken }) { return 1 }
        return findings.isEmpty ? 0 : 3
    }

    public struct Outcome: Sendable {
        public var lines: [String] = []
        public var exitCode: Int32 = 0
        public var launched: TerminalHandoff.Launched?
    }

    /// Drives the ladder. `look` re-judges between rungs; `fix` runs one quick fix and returns
    /// its output; `handoff` starts the agent with the latest findings and the reason. With
    /// `askAgent == false` it stops before the handoff.
    public static func run(askAgent: Bool, maxRungs: Int = defaultMaxRungs,
                           look: () -> Result<[RepairFinding], TerminalHandoff.Failure>,
                           fix: (RepairFinding) -> String,
                           handoff: ([RepairFinding], String) throws -> TerminalHandoff.Launched,
                           onLine: (String) -> Void = { _ in }) -> Outcome {
        var out = Outcome()
        func say(_ s: String) { out.lines.append(s); onLine(s) }
        var tried: Set<String> = []
        for _ in 0...maxRungs {
            let looked = look()
            let findings = try? looked.get()
            let error: String? = { if case .failure(let e) = looked { return e.description }; return nil }()
            switch next(findings, error: error, tried: tried, maxRungs: maxRungs) {
            case .cannotLook(let why):
                say("[ERROR] \(why)"); out.exitCode = 2; return out
            case .nothingToDo(let why):
                say("[OK] \(why)"); out.exitCode = exitCode(findings); return out
            case .quickFix(let f):
                say("-> \(f.title)")
                say("$ \(f.quickFix ?? "-")")
                let result = fix(f).trimmingCharacters(in: .whitespacesAndNewlines)
                if !result.isEmpty { say(String(result.prefix(600))) }
                tried.insert(f.id)
            case .askAgent(let why):
                say("[WARN] \(why)")
                guard askAgent else {
                    say("[OK] stopping before the handoff"); out.exitCode = 1; return out
                }
                do {
                    let launched = try handoff(findings ?? [], why)
                    out.launched = launched
                    let ran = launched.confirm()
                    say(launched.summary(confirmed: ran))
                    guard ran else { out.exitCode = 2; return out }
                } catch {
                    say("[ERROR] could not hand off: \(error)"); out.exitCode = 2; return out
                }
                out.exitCode = 1
                return out
            }
        }
        say("[WARN] ladder did not settle"); out.exitCode = 1
        return out
    }
}
