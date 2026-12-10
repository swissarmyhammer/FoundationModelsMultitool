// `PersonRule` — a deny rule of a person, as the rule gate of a host selects
// a call inside a `runCode` snippet.
//
// The rule gate of ACPAgent (FoundationModelsRules) selects a call by the
// facts of the call (the `actions` of the rule) and by the `folders` of the
// rule. This package does not link Rules. Thus this fixture does the same two
// steps on the `InnerCall` that the check of the host gets: the rule selects a
// call when the call has one of its actions and, when the rule names folders,
// when the arguments have an absolute path and each absolute path is in one of
// the folders. As in Rules, a text that does not start with `/` is not a path,
// and a call with no path is not in a folder. The check of the rule denies
// each call that the rule selects.

import Foundation
import FoundationModelsExtras

@testable import FoundationModelsMultitool

/// A deny rule of a person: its actions and its folders.
struct PersonRule: Sendable, CustomStringConvertible {
    /// The code of a call that the rule denies.
    static let deniedCode = "RULE_DENIED"

    /// The message of a call that the rule denies.
    static let deniedMessage = "The rule of the person denies this call."

    /// The facts that the rule selects: a call with one of them.
    let actions: Set<OperationFact>

    /// The folders of the rule, each as the prefix of an absolute path, or
    /// none for each call of the actions.
    let folders: [String]

    /// Makes a rule.
    ///
    /// - Parameters:
    ///   - actions: The facts that the rule selects.
    ///   - folders: The folders of the rule. The default is none.
    init(actions: Set<OperationFact>, folders: [String] = []) {
        self.actions = actions
        self.folders = folders
    }

    /// The actions and the folders of the rule, for the name of a case.
    var description: String {
        let names = actions.map(\.rawValue).sorted().joined(separator: ", ")
        return folders.isEmpty ? "actions [\(names)]" : "actions [\(names)] in \(folders)"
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
    /// - Returns: `true` when the call has one of the actions and, for a rule
    ///   with folders, its arguments have an absolute path and each absolute
    ///   path is in one of the folders.
    func selects(_ call: InnerCall) -> Bool {
        guard !actions.isDisjoint(with: call.facts) else {
            return false
        }
        guard !folders.isEmpty else {
            return true
        }
        let paths = Self.texts(inJSON: call.argumentsJSON).filter { $0.hasPrefix("/") }
        return !paths.isEmpty && paths.allSatisfy { path in folders.contains { path.hasPrefix($0) } }
    }

    /// Gives each text value of a JSON document, at each depth.
    ///
    /// - Parameter json: The JSON text.
    /// - Returns: The text values, or none when the text is not JSON.
    private static func texts(inJSON json: String) -> [String] {
        guard let data = json.data(using: .utf8), let value = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        return texts(in: value)
    }

    /// Gives each text value of a decoded JSON value, at each depth.
    ///
    /// - Parameter value: The value.
    /// - Returns: The text values.
    private static func texts(in value: Any) -> [String] {
        switch value {
        case let text as String:
            [text]
        case let array as [Any]:
            array.flatMap { texts(in: $0) }
        case let object as [String: Any]:
            object.values.flatMap { texts(in: $0) }
        default:
            []
        }
    }
}
