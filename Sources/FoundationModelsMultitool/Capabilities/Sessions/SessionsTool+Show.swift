// The rule of `show sessions` with no `id` (TestudoApp D250): it gives the
// list, as `list sessions` does.
//
// The resolver of the operations reads only the `op` to choose an operation,
// and `show sessions` is `show session` for it. Thus the tool changes the op
// before the resolver. Then the filters of the call reach `list sessions`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

extension SessionsTool {
    /// Each op that shows a session, compacted (``compacted(_:)``): each name
    /// of the verb alone, and with each number of the noun, in the two word
    /// orders.
    private static let showOps: Set<String> = {
        let table = SessionNames.session
        let verbs = table.verbNames(of: ShowSession.self)
        let pairs = verbs.flatMap { verb in
            [table.singular, table.plural].flatMap { noun in [verb + noun, noun + verb] }
        }
        return Set(verbs + pairs)
    }()

    /// The keys that name one session, compacted (``compacted(_:)``).
    private static let sessionKeys = Set(
        ([SessionNames.sessionKeyName] + SessionNames.sessionKeyAliases).map(compacted))

    /// Gives the payload of `list sessions` for a call that shows a session
    /// and has no `id`, and the payload of `show session` for a call that has
    /// one.
    ///
    /// A blank `id` is no `id`: the payload loses it, so an alias with a value
    /// names the session. The payload keeps each other field, so the list has
    /// the filters of the call.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The payload with the op of the operation, or `arguments` with
    ///   no change when the call does not show a session.
    static func resolvingShow(in arguments: GeneratedContent) -> GeneratedContent {
        guard case .structure(let properties, let orderedKeys) = arguments.kind,
            let opKey = properties.keys.first(where: { compacted($0) == OperationKeys.opFieldName }),
            let op = try? properties[opKey]?.value(String.self), showOps.contains(compacted(op))
        else {
            return arguments
        }
        let idKeys = properties.keys.filter { key in sessionKeys.contains(compacted(key)) }
        let blankKeys = idKeys.filter { key in properties[key].map(isBlank) ?? true }
        let givesList = blankKeys.count == idKeys.count
        var fields = properties.filter { key, _ in !blankKeys.contains(key) }
        fields[opKey] = GeneratedContent(givesList ? ListSessions.opString : ShowSession.opString)
        return GeneratedContent(
            kind: .structure(properties: fields, orderedKeys: orderedKeys.filter { fields[$0] != nil }))
    }

    /// A name in lower case, with letters and digits only, so `show_sessions`,
    /// `show sessions` and `showSessions` are one name.
    ///
    /// - Parameter name: The name, as the model wrote it.
    /// - Returns: The compacted name.
    private static func compacted(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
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
            text.allSatisfy(\.isWhitespace)
        default:
            false
        }
    }
}
