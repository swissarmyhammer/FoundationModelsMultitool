// The one step that reads the payload of a `sessions` call before the resolver
// of the operations reads it (TestudoApp D250, D86).
//
// It has three rules:
//
// - A key with no value never hides a key with a value. The resolver takes the
//   name of a parameter before its aliases, also when the name has no value.
//   Thus `{"folder": null, "cwd": "/a"}` of `add session` must lose its
//   `folder`. Only the names of one parameter of the operation of the call
//   count: `list sessions` does not read `folder`, so a blank `cwd` of it stays.
// - A new name never wins against a name that worked before. `cwd` was the name
//   of the `folder` of `add session`, so `cwd` wins when the call has the two.
// - `show sessions` with no `id` gives the list, as `list sessions` does. The
//   resolver reads only the `op` to choose an operation, and `show sessions` is
//   `show session` for it. Thus the step changes the op. Then the filters of
//   the call reach `list sessions`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Reads the payload of a call of the `sessions` tool, and gives the payload
/// for the resolver of the operations.
struct SessionsPayloadReader: Sendable {
    /// The tool, which tells the operation of a payload.
    private let tool: OperationTool<SessionsToolContext>

    /// The names of each parameter of each operation, by its op string.
    private let parameterNames: [String: [Set<String>]]

    /// Makes the reader of a tool.
    ///
    /// - Parameter tool: The tool of the operations.
    init(tool: OperationTool<SessionsToolContext>) {
        self.tool = tool
        parameterNames = Dictionary(
            tool.operationDescriptors.map { ($0.opString, Self.parameterNames(of: $0)) }, uniquingKeysWith: +)
    }

    /// The payload that the resolver reads.
    ///
    /// - Parameter arguments: The payload of the model, or that payload in one
    ///   `arguments` key.
    /// - Returns: The payload with the rules of this file in one `arguments`
    ///   key, or `arguments` with no change when it names no operation.
    func payload(of arguments: GeneratedContent) -> GeneratedContent {
        let content = OperationResolver.unwrappingArguments(arguments)
        guard case .structure(var fields, _) = content.kind,
            var opString = opString(of: content, fields: fields)
        else {
            return arguments
        }
        fields = removingHiddenBlanks(from: fields, of: opString)
        switch opString {
        case AddSession.opString:
            Self.preferOldFolder(in: &fields)
        case ShowSession.opString:
            opString = shownOpString(in: &fields)
        default:
            break
        }
        for key in fields.keys where VerbSynonyms.normalized(key) == OperationKeys.opFieldName {
            fields[key] = GeneratedContent(opString)
        }
        return Self.payload(of: fields)
    }

    /// The op string of the operation that a call runs.
    ///
    /// A call with no op runs the operation that reads each of its keys. Two
    /// names of one parameter fit no operation, so the blanks that another name
    /// can hide go out before the match.
    ///
    /// - Parameters:
    ///   - content: The payload.
    ///   - fields: The fields of the payload.
    /// - Returns: The op string, or `nil` when the call names no operation.
    private func opString(of content: GeneratedContent, fields: [String: GeneratedContent]) -> String? {
        guard let op = OperationResolver.explicitOpString(of: content) else {
            let given = Self.removingHiddenBlanks(from: fields, among: parameterNames.values.flatMap(\.self))
            return (try? tool.operation(for: Self.payload(of: given)))?.opString
        }
        return opString(named: op)
    }

    /// The op string of the operation that an op names.
    ///
    /// The resolver does not read an op of one word that has the verb and the
    /// noun, for example the name `showSessions` of code mode. Thus such an op
    /// is split at each place, until the two parts name an operation.
    ///
    /// - Parameter op: The op, as the model wrote it.
    /// - Returns: The op string, or `nil` when the op names no operation.
    private func opString(named op: String) -> String? {
        let splits = op.indices.dropFirst().lazy.map { index in "\(op[..<index]) \(op[index...])" }
        let names = [[op], op.contains(where: \.isWhitespace) ? [] : Array(splits)].joined()
        return names.lazy
            .compactMap { name in
                try? tool.operation(for: Self.payload(of: [OperationKeys.opFieldName: GeneratedContent(name)]))
            }
            .first?.opString
    }

    /// The payload of some fields, in one `arguments` key.
    ///
    /// The tool takes a payload out of one `arguments` key, and no more than
    /// one. This file reads fields that are out of that key. With no new key,
    /// the tool would take a second `arguments` key of the model away.
    ///
    /// - Parameter fields: The fields.
    /// - Returns: The payload.
    private static func payload(of fields: [String: GeneratedContent]) -> GeneratedContent {
        let payload = GeneratedContent(kind: .structure(properties: fields, orderedKeys: fields.keys.sorted()))
        return GeneratedContent(kind: .structure(properties: [wrapperKey: payload], orderedKeys: [wrapperKey]))
    }

    // MARK: - The rules

    /// The fields of a call of one operation with no hidden blanks.
    ///
    /// - Parameters:
    ///   - fields: The fields of the payload.
    ///   - opString: The op string of the operation.
    /// - Returns: The fields that stay.
    private func removingHiddenBlanks(
        from fields: [String: GeneratedContent], of opString: String
    ) -> [String: GeneratedContent] {
        Self.removingHiddenBlanks(from: fields, among: parameterNames[opString] ?? [])
    }

    /// Removes each key with no value when another name of the same parameter
    /// has a value. A key with no value stays when it is the only one, because
    /// the operation has a corrective for a blank text.
    ///
    /// - Parameters:
    ///   - fields: The fields of the payload.
    ///   - parameterNames: The names of each parameter.
    /// - Returns: The fields that stay.
    private static func removingHiddenBlanks(
        from fields: [String: GeneratedContent], among parameterNames: [Set<String>]
    ) -> [String: GeneratedContent] {
        let given = Set(fields.filter { !isBlank($0.value) }.keys.map(VerbSynonyms.normalized))
        return fields.filter { key, value in
            let name = VerbSynonyms.normalized(key)
            return !isBlank(value)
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

    /// The op string of a call that shows a session: `list sessions` when the
    /// call has no `id`. A blank `id` is no `id`, and goes out of the payload.
    ///
    /// - Parameter fields: The fields of the payload.
    /// - Returns: The op string.
    private func shownOpString(in fields: inout [String: GeneratedContent]) -> String {
        fields = fields.filter { key, value in !(Self.namesSession(key) && Self.isBlank(value)) }
        guard !fields.keys.contains(where: Self.namesSession) else {
            return ShowSession.opString
        }
        fields = removingHiddenBlanks(from: fields, of: ListSessions.opString)
        return ListSessions.opString
    }

    // MARK: - The names

    /// The keys that name one session, normalized.
    private static let sessionKeys = Set(
        ([SessionNames.sessionKeyName] + SessionNames.sessionKeyAliases).map(VerbSynonyms.normalized))

    /// The key that a payload can be in.
    private static let wrapperKey = "arguments"

    /// The key of the folder of `add session`.
    private static let folderKey = "folder"

    /// The old key of the folder of `add session`.
    private static let oldFolderKey = "cwd"

    /// The names of each parameter of an operation that has more than one
    /// name, normalized: the name and its aliases.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The names.
    private static func parameterNames(of operation: OperationDescriptor) -> [Set<String>] {
        operation.parameters
            .map { parameter in Set(([parameter.name] + parameter.aliases).map(VerbSynonyms.normalized)) }
            .filter { $0.count > 1 }
    }

    /// Tells if a key names one session: `id` or one of its aliases.
    ///
    /// - Parameter key: The key, as the model wrote it.
    /// - Returns: `true` for a key of the session.
    private static func namesSession(_ key: String) -> Bool {
        sessionKeys.contains(VerbSynonyms.normalized(key))
    }

    // MARK: - The values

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
