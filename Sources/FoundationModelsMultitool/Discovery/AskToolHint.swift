import Foundation
import Operations

/// Builds the repair hints of a snippet that reached for the `ask` tool where
/// it is not, or for a removed `elicit` global.
///
/// A host mounts the `ask` tool only when a person is present (see
/// ``AskTool``). Multitool keeps the run-time rule of the user presence
/// (``MultiTool/asksUser(_:)``) only for these hints: a `tools.ask` call in a
/// headless run gets ``noUserPresentHint``, and not the unknown-tool hint,
/// which would tell the model to search for a tool that no search can find.
///
/// The sandbox global `elicit` and its helpers are removed: the model asks a
/// question with `tools.ask`, by one way only. JavaScriptCore answers a call
/// of `elicit` with `ReferenceError: Can't find variable: elicit`, and
/// ``removedElicit(message:snippet:asksUser:)`` names the `tools.ask` verb that
/// takes the place of each `elicit` call of the snippet. The name `elicit` has
/// no stub in the sandbox, for the reason that ``UnavailableGlobalHint`` gives.
enum AskToolHint {
    /// The hint of a `tools.ask` call in a run that has no user to ask.
    static let noUserPresentHint = "\(toolsPrefix)\(AskTool.toolName) is not available: no user is present in this session"

    /// The prefix of each verb path in a snippet.
    private static let toolsPrefix = "tools."

    /// The name of the removed global.
    private static let removedGlobalName = "elicit"

    /// The text that opens the hint of a removed `elicit` global.
    private static let removedSentence =
        "The \(removedGlobalName) globals are removed. Ask the user with \(toolsPrefix)\(AskTool.toolName):"

    /// One removed call shape, and the `tools.ask` verb that takes its place.
    private struct Row {
        /// The removed call, as the hint names it, for example `elicit.confirm`.
        let removedCall: String

        /// The operation that takes its place.
        let operation: any OperationDefinition.Type

        /// The arguments of the operation that the hint names, in order.
        let arguments: [String]

        /// The sentence of the row, for example
        /// `elicit.confirm is now tools.ask.confirmAsk({ message })`.
        var sentence: String {
            let path = "\(toolsPrefix)\(AskTool.toolName).\(OperationVerbTool.verbName(for: operation.opString))"
            return "\(removedCall) is now \(path)({ \(arguments.joined(separator: ", ")) })"
        }

        /// The row of a removed helper: its arguments are each parameter of
        /// the operation.
        ///
        /// - Parameters:
        ///   - member: the name of the helper on `elicit`, for example
        ///     `confirm`.
        ///   - operation: the operation that takes its place.
        /// - Returns: the row.
        static func helper(_ member: String, _ operation: any OperationDefinition.Type) -> Row {
            Row(
                removedCall: "\(removedGlobalName).\(member)", operation: operation,
                arguments: operation.parameterMetadata.map(\.name))
        }
    }

    /// The name of the `message` parameter, which the text short form of
    /// `elicit` takes alone.
    private static let messageParameter = "message"

    /// The rows of the helpers, by their name on `elicit`.
    private static let helperRows: [String: Row] = [
        "confirm": .helper("confirm", ConfirmAsk.self),
        "choose": .helper("choose", ChooseAsk.self),
        "chooseMany": .helper("chooseMany", ChooseManyAsk.self),
        "askText": .helper("askText", TextAsk.self),
        "askNumber": .helper("askNumber", NumberAsk.self),
    ]

    /// The rows of a call of `elicit` itself: the text short form and the
    /// request object.
    private static let callRows = [
        Row(removedCall: "\(removedGlobalName)(\"question\")", operation: TextAsk.self, arguments: [messageParameter]),
        Row(
            removedCall: "\(removedGlobalName)({ \(messageParameter), requestedSchema })", operation: FormAsk.self,
            arguments: FormAsk.parameterMetadata.map(\.name)),
    ]

    /// The hint of a `tools.ask` call in a run that has no user to ask, or
    /// `nil`.
    ///
    /// - Parameters:
    ///   - message: the message text of the thrown JS exception.
    ///   - asksUser: tells if a user can answer a question in this run.
    /// - Returns: ``noUserPresentHint`` when `asksUser` is `false` and
    ///   `message` names a `tools.ask` path; else `nil`.
    static func headless(message: String, asksUser: Bool) -> String? {
        guard !asksUser, UnknownToolHint.referencedToolPaths(in: message).contains(where: isAskPath) else {
            return nil
        }
        return noUserPresentHint
    }

    /// The hint of a call of a removed `elicit` global, or `nil`.
    ///
    /// The hint names the `tools.ask` verb of each `elicit` call that the
    /// snippet makes. A snippet that names `elicit` with no call shape that
    /// the hint knows gets the rows of a call of `elicit` itself. In a run
    /// with no user to ask, the hint ends with ``noUserPresentHint``.
    ///
    /// - Parameters:
    ///   - message: the message text of the thrown JS exception.
    ///   - snippet: the model's own `runCode` source.
    ///   - asksUser: tells if a user can answer a question in this run.
    /// - Returns: the hint when `message` names `elicit` as a missing
    ///   variable; else `nil`.
    static func removedElicit(message: String, snippet: String, asksUser: Bool) -> String? {
        let missing = /Can't find variable: ([A-Za-z_$][A-Za-z0-9_$]*)/
        guard message.firstMatch(of: missing)?.1 == Substring(removedGlobalName) else { return nil }
        let members = snippet.matches(of: /\belicit\.([A-Za-z_$][A-Za-z0-9_$]*)/).map { String($0.1) }
        let helpers = members.reduce(into: [Row]()) { rows, member in
            guard let row = helperRows[member], !rows.contains(where: { $0.removedCall == row.removedCall }) else {
                return
            }
            rows.append(row)
        }
        let callsItself = snippet.contains(/\belicit\s*\(/)
        let rows = helpers + (callsItself || helpers.isEmpty ? callRows : [])
        let hint = "\(removedSentence) \(rows.map(\.sentence).joined(separator: "; "))."
        return asksUser ? hint : "\(hint) \(noUserPresentHint)."
    }

    /// Tells if a verb path is under the `ask` tool.
    ///
    /// - Parameter path: a `tools.*` path, without its `tools.` prefix.
    /// - Returns: `true` for `ask` and for each `ask.<verb>`.
    private static func isAskPath(_ path: String) -> Bool {
        path == AskTool.toolName || path.hasPrefix("\(AskTool.toolName).")
    }
}
