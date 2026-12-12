// `PersonRule` — a deny rule of a person, as the rule gate of a host selects
// a call inside a `runCode` snippet.
//
// The rule gate of ACPAgent (FoundationModelsRules) selects a call by the
// facts of the call (the `actions` of the rule). A rule has no folder: the OS
// protects the files. This package does not link Rules. Thus this fixture does
// the same step on the `InnerCall` that the check of the host gets, and on the
// field that the field check of the host gets: the rule selects a call when
// the call has one of its actions. The check of the rule denies each call that
// the rule selects.
//
// The action `first-read` is a fact of Rules only: `OperationFact` does not
// have it. A host gives it to an unresolved call (`InnerCall.isUnresolved`),
// with each other fact (`RuleWork.unknownFacts`). A rule of this fixture with
// `firstRead` does the same.
//
// A rule can also name operations, as the `commands` hint of a rule does, and
// sessions. A rule that is limited to sessions selects a call whose arguments
// name one of them, and a call whose arguments name none: it cannot prove that
// such a call is about another session (fail closed).

import Foundation
import FoundationModelsExtras

@testable import FoundationModelsMultitool

/// A deny rule of a person: its actions or its operations, and its sessions.
struct PersonRule: Sendable, CustomStringConvertible {
    /// The code of a call that the rule denies.
    static let deniedCode = "RULE_DENIED"

    /// The message of a call that the rule denies.
    static let deniedMessage = "The rule of the person denies this call."

    /// The facts that the rule selects: a call with one of them.
    let actions: Set<OperationFact>

    /// `true` for a rule whose actions have `first-read`: it selects each
    /// unresolved call.
    let firstRead: Bool

    /// The op strings of the operations that the rule selects, or none for a
    /// rule about actions.
    let commands: Set<String>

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
        self.actions = []
        self.firstRead = false
        self.commands = commands
        self.sessions = sessions
    }

    /// Makes a rule.
    ///
    /// - Parameters:
    ///   - actions: The facts that the rule selects.
    ///   - firstRead: `true` when the actions have `first-read`. The default
    ///     is `false`.
    init(actions: Set<OperationFact>, firstRead: Bool = false) {
        self.actions = actions
        self.firstRead = firstRead
        self.commands = []
        self.sessions = []
    }

    /// The actions of the rule, for the name of a case.
    var description: String {
        guard commands.isEmpty else {
            return "commands \(commands.sorted()) of sessions \(sessions.sorted())"
        }
        let ruleOnly = firstRead ? ["first-read"] : []
        let names = (actions.map(\.rawValue) + ruleOnly).sorted().joined(separator: ", ")
        return "actions [\(names)]"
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
    /// - Returns: `true` when the call has one of the actions, or runs one of
    ///   the operations of the rule.
    func selects(_ call: InnerCall) -> Bool {
        let isCommand = call.operation.map { commands.contains($0.opString) } ?? false
        guard isCommand || !actions.isDisjoint(with: call.facts) || (firstRead && call.isUnresolved) else {
            return false
        }
        return canBeOfItsSessions([call.argumentsJSON])
    }

    /// The field check of the host with this rule: it denies each field that
    /// the rule selects, and allows each other field.
    var fieldCheck: any GraphQLFieldCheck {
        FieldCheck(rule: self)
    }

    /// The rule as the field check of a host.
    private struct FieldCheck: GraphQLFieldCheck {
        /// The rule.
        let rule: PersonRule

        /// Denies a field that has one of the actions of the rule.
        ///
        /// - Parameter work: The field.
        /// - Returns: The denial, or `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            let facts = work.operations.flatMap(\.facts)
            let isCommand = work.operations.contains { rule.commands.contains($0.op) }
            let arguments = [work.fieldArgumentsJSON, work.rootArgumentsJSON]
            guard isCommand || !rule.actions.isDisjoint(with: facts), rule.canBeOfItsSessions(arguments) else {
                return nil
            }
            return GraphQLFieldDenial(code: PersonRule.deniedCode, message: PersonRule.deniedMessage)
        }
    }

    /// Tells whether arguments can be of the sessions of the rule.
    ///
    /// - Parameter argumentsJSON: Each argument text of the call or the field,
    ///   as JSON.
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
