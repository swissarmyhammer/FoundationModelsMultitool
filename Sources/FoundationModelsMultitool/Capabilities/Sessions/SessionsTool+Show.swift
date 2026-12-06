// The rule of `show sessions` with no `id` (TestudoApp D250): it gives the
// list, as `list sessions` does.
//
// The resolver of the operations reads only the `op` to choose an operation,
// and `show sessions` is `show session` for it. Thus the tool changes the op
// before the resolver. Then the filters of the call reach `list sessions`.
//
// The rule must read the payload as `OperationResolver` of Extras reads it.
// The functions of Extras for this (`unwrappingArguments(_:)` and
// `explicitOpString(of:)`) are internal, thus this file states the same two
// rules. Use the functions of Extras here when they are public.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

extension SessionsTool {
    /// Each op that shows a session, compacted (``compactedOp(_:)``): each
    /// name of the verb alone, and with each number of the noun, in the two
    /// word orders.
    private static let showOps: Set<String> = {
        let table = SessionNames.session
        let verbs = table.verbNames(of: ShowSession.self)
        let pairs = verbs.flatMap { verb in
            [table.singular, table.plural].flatMap { noun in [verb + noun, noun + verb] }
        }
        return Set(verbs + pairs)
    }()

    /// The keys that name one session, normalized.
    private static let sessionKeys = Set(
        ([SessionNames.sessionKeyName] + SessionNames.sessionKeyAliases).map(VerbSynonyms.normalized))

    /// The key that a caller sometimes puts a whole payload into, normalized.
    private static let wrapperKey = "arguments"

    /// Gives the payload of `list sessions` for a call that shows a session
    /// and has no `id`, and the payload of `show session` for a call that has
    /// one.
    ///
    /// A blank `id` is no `id`: the payload loses it, so an alias with a value
    /// names the session. The payload keeps each other field, so the list has
    /// the filters of the call.
    ///
    /// - Parameter arguments: The payload of the model, or that payload in one
    ///   `arguments` key.
    /// - Returns: The payload with the op of the operation, or `arguments` with
    ///   no change when the call does not show a session.
    static func resolvingShow(in arguments: GeneratedContent) -> GeneratedContent {
        guard case .structure(let properties, let orderedKeys) = unwrapped(arguments).kind,
            let op = explicitOp(of: properties), showOps.contains(compactedOp(op))
        else {
            return arguments
        }
        var fields = properties.filter { key, value in !(namesSession(key) && isBlank(value)) }
        let givesList = !fields.keys.contains(where: namesSession)
        fields[OperationKeys.opFieldName] = GeneratedContent(givesList ? ListSessions.opString : ShowSession.opString)
        let keys = orderedKeys.filter { key in fields[key] != nil && key != OperationKeys.opFieldName }
        return GeneratedContent(
            kind: .structure(properties: fields, orderedKeys: [OperationKeys.opFieldName] + keys))
    }

    /// The payload in the one `arguments` key of `content`, as an object or as
    /// JSON text, or `content` when it has no such key.
    ///
    /// - Parameter content: The payload of the model.
    /// - Returns: The payload with the `op` key.
    private static func unwrapped(_ content: GeneratedContent) -> GeneratedContent {
        guard case .structure(let properties, _) = content.kind, properties.count == 1,
            let (key, value) = properties.first, VerbSynonyms.normalized(key) == wrapperKey
        else {
            return content
        }
        if case .string(let text) = value.kind {
            return (try? GeneratedContent(json: text)) ?? content
        }
        return value
    }

    /// The op that the resolver uses: the first text that is not empty, from
    /// the key `op` and then from each other spelling of it in sorted order.
    ///
    /// - Parameter properties: The fields of the payload.
    /// - Returns: The op, or `nil` when the payload has none.
    private static func explicitOp(of properties: [String: GeneratedContent]) -> String? {
        let name = OperationKeys.opFieldName
        let otherKeys = properties.keys.filter { key in key != name && VerbSynonyms.normalized(key) == name }
        return ([name] + otherKeys.sorted())
            .compactMap { key in try? properties[key]?.value(String.self) }
            .first { op in !op.isEmpty }
    }

    /// An op in lower case with no separator, so `show_sessions`,
    /// `show sessions` and `showSessions` are one op.
    ///
    /// - Parameter op: The op, as the model wrote it.
    /// - Returns: The compacted op.
    private static func compactedOp(_ op: String) -> String {
        VerbSynonyms.normalized(op).filter { !$0.isWhitespace }
    }

    /// Tells if a key names one session: `id` or one of its aliases.
    ///
    /// - Parameter key: The key, as the model wrote it.
    /// - Returns: `true` for a key of the session.
    private static func namesSession(_ key: String) -> Bool {
        sessionKeys.contains(VerbSynonyms.normalized(key))
    }

    /// Tells if a field has no value: null, or a text with only space.
    ///
    /// - Parameter value: The value of the field.
    /// - Returns: `true` for a field with no value.
    private static func isBlank(_ value: GeneratedContent) -> Bool {
        switch value.kind {
        case .null:
            true
        case .string(let text):
            SessionsToolInput.nonBlank(text) == nil
        default:
            false
        }
    }
}
