// `PersonRule` — a deny rule of a person, as the rule gate of a host selects
// a call inside a `runCode` snippet.
//
// The rule gate of ACPAgent (FoundationModelsRules) selects a call by the tool
// and its arguments: the whole call is one event. A rule has no folder: the OS
// protects the files. This package does not link Rules. Thus this fixture does
// the same step on the `InnerCall` that the check of the host gets: the rule
// selects a call when the call runs one of its operations, or has one of its
// paths (the name of a sandbox global, for example `status`). The check of the
// rule denies each call that the rule selects.
//
// A rule can also name sessions. A rule that is limited to sessions selects a
// call whose arguments name one of them, and a call whose arguments name none:
// it cannot prove that such a call is about another session (fail closed).

import Foundation

@testable import FoundationModelsMultitool

/// A deny rule of a person: its operations or its paths, and its sessions.
struct PersonRule: Sendable, CustomStringConvertible {
    /// The code of a call that the rule denies.
    static let deniedCode = "RULE_DENIED"

    /// The message of a call that the rule denies.
    static let deniedMessage = "The rule of the person denies this call."

    /// The op strings of the operations that the rule selects.
    let commands: Set<String>

    /// The paths of the calls that the rule selects, for example `status` or `shell.run`.
    let paths: Set<String>

    /// The ids of the sessions that the rule is limited to, or none for each
    /// session.
    let sessions: Set<String>

    /// The keys of the arguments that name a session.
    private static let sessionKeys = ["id", "sessionId", "session"]

    /// Makes a rule about operations.
    ///
    /// - Parameters:
    ///   - commands: The op strings of the operations that the rule selects.
    ///   - sessions: The sessions that the rule is limited to. The default is
    ///     none: each session.
    init(commands: Set<String>, sessions: Set<String> = []) {
        self.commands = commands
        self.paths = []
        self.sessions = sessions
    }

    /// Makes a rule about the paths of calls.
    ///
    /// - Parameter paths: The paths that the rule selects, for example the name of a sandbox global.
    init(paths: Set<String>) {
        self.commands = []
        self.paths = paths
        self.sessions = []
    }

    /// The operations, the paths and the sessions of the rule, for the name of a case.
    var description: String {
        paths.isEmpty
            ? "commands \(commands.sorted()) of sessions \(sessions.sorted())" : "paths \(paths.sorted())"
    }

    /// The check of the host with this rule: it denies each call that the
    /// rule selects, and allows each other call.
    var check: InnerCallCheck {
        { [self] call in
            selects(call) ? .deny(code: Self.deniedCode, message: Self.deniedMessage) : .allow
        }
    }

    /// Tells whether the rule selects a call.
    ///
    /// - Parameter call: The call that the check of the host gets.
    /// - Returns: `true` when the call runs one of the operations of the rule, or has one of its paths.
    func selects(_ call: InnerCall) -> Bool {
        let isCommand = call.operation.map { commands.contains($0.opString) } ?? false
        guard isCommand || paths.contains(call.path) else {
            return false
        }
        return canBeOfItsSessions([call.argumentsJSON])
    }

    /// Tells whether arguments can be of the sessions of the rule.
    ///
    /// - Parameter argumentsJSON: Each argument text of the call, as JSON.
    /// - Returns: `true` for a rule with no session, for arguments that name
    ///   one of its sessions, and for arguments that name no session.
    private func canBeOfItsSessions(_ argumentsJSON: [String]) -> Bool {
        guard !sessions.isEmpty else {
            return true
        }
        let named = argumentsJSON.flatMap { text in
            let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
            return Self.sessionKeys.compactMap { object?[$0] as? String }
        }
        return named.isEmpty || named.contains(where: sessions.contains)
    }
}
