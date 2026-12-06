// The one step that reads the payload of a `sessions` call before the resolver
// of the operations reads it (TestudoApp D250, D86).
//
// It has three rules:
//
// - A key with no value never hides a key with a value. The resolver takes the
//   name of a parameter before its aliases, also when the name has no value.
//   Thus `{"folder": null, "cwd": "/a"}` must lose its `folder`.
// - A new name never wins against a name that worked before. `cwd` was the name
//   of the `folder` of `add session`, so `cwd` wins when the call has the two.
// - `show sessions` with no `id` gives the list, as `list sessions` does. The
//   resolver reads only the `op` to choose an operation, and `show sessions` is
//   `show session` for it. Thus the step changes the op. Then the filters of
//   the call reach `list sessions`.
//
// The step must read the payload as `OperationResolver` of Extras reads it. The
// functions of Extras for this (`unwrappingArguments(_:)` and
// `explicitOpString(of:)`) are internal, thus this file states the same two
// rules. Use the functions of Extras here when they are public.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Reads the payload of a call of the `sessions` tool, and gives the payload
/// for the resolver of the operations.
struct SessionsPayloadReader: Sendable {
    /// The names of each parameter of each operation, normalized: the name and
    /// its aliases.
    private let parameterNames: [Set<String>]

    /// Makes the reader of some operations.
    ///
    /// - Parameter operations: The operations of the tool, with the aliases of
    ///   each parameter.
    init(operations: [OperationDescriptor]) {
        let names = operations.flatMap(\.parameters).map { parameter in
            Set(([parameter.name] + parameter.aliases).map(VerbSynonyms.normalized))
        }
        parameterNames = Array(Set(names.filter { $0.count > 1 }))
    }

    /// The payload that the resolver reads.
    ///
    /// - Parameter arguments: The payload of the model, or that payload in one
    ///   `arguments` key.
    /// - Returns: The payload with the rules of this file, or `arguments` with
    ///   no change when it is not an object.
    func payload(of arguments: GeneratedContent) -> GeneratedContent {
        guard case .structure(var fields, let orderedKeys) = Self.unwrapped(arguments).kind else {
            return arguments
        }
        fields = removingHiddenBlanks(from: fields)
        if let op = Self.explicitOp(of: fields).map(Self.compactedOp) {
            if Self.addOps.contains(op) {
                Self.preferOldFolder(in: &fields)
            }
            if Self.showOps.contains(op) {
                Self.resolveShow(in: &fields)
            }
        }
        return GeneratedContent(
            kind: .structure(properties: fields, orderedKeys: orderedKeys.filter { fields[$0] != nil }))
    }

    // MARK: - The rules

    /// Removes each key with no value when another name of the same parameter
    /// has a value. A key with no value stays when it is the only one, because
    /// the operation has a corrective for a blank text.
    ///
    /// - Parameter fields: The fields of the payload.
    /// - Returns: The fields that stay.
    private func removingHiddenBlanks(from fields: [String: GeneratedContent]) -> [String: GeneratedContent] {
        let given = Set(fields.filter { !Self.isBlank($0.value) }.keys.map(VerbSynonyms.normalized))
        return fields.filter { key, value in
            let name = VerbSynonyms.normalized(key)
            return !Self.isBlank(value)
                || !parameterNames.contains { names in names.contains(name) && !names.isDisjoint(with: given) }
        }
    }

    /// Removes the `folder` of an `add session` call that has `cwd` with a
    /// value. `cwd` was the only name that the operation read.
    ///
    /// - Parameter fields: The fields of the payload.
    private static func preferOldFolder(in fields: inout [String: GeneratedContent]) {
        let hasOldFolder = fields.contains { key, value in
            VerbSynonyms.normalized(key) == oldFolderKey && !isBlank(value)
        }
        if hasOldFolder {
            fields = fields.filter { key, _ in VerbSynonyms.normalized(key) != folderKey }
        }
    }

    /// Gives a call that shows a session the op `list sessions` when it has no
    /// `id`, and the op `show session` when it has one. A blank `id` is no
    /// `id`, and goes out of the payload.
    ///
    /// - Parameter fields: The fields of the payload.
    private static func resolveShow(in fields: inout [String: GeneratedContent]) {
        fields = fields.filter { key, value in !(namesSession(key) && isBlank(value)) }
        let opKeys = fields.keys.filter { VerbSynonyms.normalized($0) == OperationKeys.opFieldName }
        let op = fields.keys.contains(where: namesSession) ? ShowSession.opString : ListSessions.opString
        for key in opKeys {
            fields[key] = GeneratedContent(op)
        }
    }

    // MARK: - The names

    /// Each op that shows a session.
    private static let showOps = compactedOps(of: ShowSession.self)

    /// Each op that starts a session.
    private static let addOps = compactedOps(of: AddSession.self)

    /// The keys that name one session, normalized.
    private static let sessionKeys = Set(
        ([SessionNames.sessionKeyName] + SessionNames.sessionKeyAliases).map(VerbSynonyms.normalized))

    /// The key of the folder of `add session`.
    private static let folderKey = "folder"

    /// The old key of the folder of `add session`.
    private static let oldFolderKey = "cwd"

    /// The key that a caller sometimes puts a whole payload into, normalized.
    private static let wrapperKey = "arguments"

    /// Each op of an operation of the noun `session`, compacted
    /// (``compactedOp(_:)``): each name of the verb alone, and with each number
    /// of the noun, in the two word orders.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The ops.
    private static func compactedOps(of operation: any OperationDefinition.Type) -> Set<String> {
        let table = SessionNames.session
        let verbs = table.verbNames(of: operation)
        let pairs = verbs.flatMap { verb in
            [table.singular, table.plural].flatMap { noun in [verb + noun, noun + verb] }
        }
        return Set(verbs + pairs)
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

    // MARK: - The payload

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
