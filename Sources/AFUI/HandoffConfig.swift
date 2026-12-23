import Foundation

/// Which terminal opens a handoff and which coding agents it can start. Read from a JSON file.
/// Only the agent handoff needs it: the palette, components and snapshots need no settings.
public struct HandoffConfig: Sendable, Equatable {
    /// The terminal app that runs `.command` files, as an absolute path.
    public let terminalApp: String
    /// The agents on offer. The first one is used when the caller does not choose.
    public let agents: [AgentTarget]

    /// Names another config file in place of `defaultPath`.
    public static let pathEnv = "AF_UI_CONFIG"

    public static func defaultPath() -> String { NSHomeDirectory() + "/.config/af-ui/config.json" }

    private struct File: Decodable {
        struct Agent: Decodable {
            let id: String
            let label: String
            let command: [String]
        }
        let terminalApp: String
        let agents: [Agent]
    }

    public static func load(env: [String: String] = ProcessInfo.processInfo.environment) throws -> HandoffConfig {
        let path = env[pathEnv].flatMap { $0.isEmpty ? nil : $0 } ?? defaultPath()
        guard let data = FileManager.default.contents(atPath: path) else {
            throw TerminalHandoff.Failure(
                "no config file at \(path). Copy examples/config.example.json there, or set \(pathEnv) to another file.")
        }
        return try parse(data, source: path)
    }

    /// Decodes and checks a config. `source` only names the file in error messages.
    public static func parse(_ data: Data, source: String) throws -> HandoffConfig {
        func bad(_ why: String) -> TerminalHandoff.Failure { TerminalHandoff.Failure("\(source): \(why)") }
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw bad("not a valid config, it needs \"terminalApp\" and \"agents\" (\(error))")
        }
        let terminal = (file.terminalApp as NSString).expandingTildeInPath
        guard terminal.hasPrefix("/") else { throw bad("\"terminalApp\" must be an absolute path to an app") }
        guard !file.agents.isEmpty else { throw bad("\"agents\" is empty") }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        var seen: Set<String> = []
        for a in file.agents {
            // The id becomes part of a file name.
            guard !a.id.isEmpty, a.id.unicodeScalars.allSatisfy(allowed.contains) else {
                throw bad("agent id \"\(a.id)\" may only use letters, digits, dot, dash and underscore")
            }
            guard seen.insert(a.id).inserted else { throw bad("agent id \"\(a.id)\" is used twice") }
            guard let program = a.command.first, !program.isEmpty, program != AgentTarget.promptToken else {
                throw bad("agent \"\(a.id)\": \"command\" must start with a program name")
            }
            guard a.command.filter({ $0.contains(AgentTarget.promptToken) }) == [AgentTarget.promptToken] else {
                throw bad("agent \"\(a.id)\": \"command\" must contain \(AgentTarget.promptToken) exactly once, as its own item")
            }
        }
        return HandoffConfig(terminalApp: terminal,
                             agents: file.agents.map { AgentTarget(id: $0.id, label: $0.label, argv: $0.command) })
    }

    public init(terminalApp: String, agents: [AgentTarget]) {
        self.terminalApp = terminalApp
        self.agents = agents
    }

    /// The agent used when the caller does not choose one.
    public func defaultAgent() throws -> AgentTarget {
        guard let first = agents.first else { throw TerminalHandoff.Failure("the config lists no agents") }
        return first
    }
}
