// The one step that reads the payload of a `sessions` call before the resolver
// of the operations reads it (TestudoApp D250, D86).
//
// It reads the payload one time, and gives one field for each parameter of the
// operation, under the name of the parameter. Each operation reads only this
// result. It has three rules:
//
// - A key with no value never hides a key with a value. The resolver takes the
//   name of a parameter before its aliases, also when the name has no value.
//   This step takes the first key of the parameter that has a value. A key
//   with no value stays when no key of the parameter has a value, because the
//   operation has a corrective for a blank text.
// - A new name never wins against a name that worked before. `cwd` was the name
//   of the `folder` of `add session`, so `cwd` comes first there.
// - An op that the tool had before and that is now a field of `edit session`
//   (`pin session`, `unpin session` and `unarchive session`) gives a
//   corrective that names `edit session` with that field. No alias can add a
//   fixed field, and a hidden operation is not permitted, so the call changes
//   nothing (TestudoApp D250).
// - A bare verb, for example `show` or `start`, names the operation of a
//   session, as it did before the share was a noun (D86).
// - An alias of a whole op, for example `unshare session` for `remove share`,
//   runs its target (``SessionNames/opAliases``). The resolver maps a verb and
//   a noun one at a time, so it cannot read such an alias.
// - `show sessions` with no `id` gives the list, as `list sessions` does. The
//   resolver reads only the `op` to choose an operation, and `show sessions` is
//   `show session` for it. Thus the step changes the op. Then the filters of
//   the call reach `list sessions`.
//
// A field has no value when it is null, or a text with only space. This is the
// same for each parameter and for the op: an op with no value is no op. An empty list is a value: `tags: []` of
// `edit session` removes each tag.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Reads the payload of a call of the `sessions` tool, and gives the payload
/// for the resolver of the operations.
struct SessionsPayloadReader: Sendable {
    /// One parameter of an operation, with each name that a call can write.
    private struct Parameter: Sendable {
        /// The name of the parameter.
        let name: String

        /// Each name that a call can write, the first name first.
        let names: [String]

        /// The keys of a payload that name this parameter, the first key
        /// first: the exact names, then the other spellings, as the resolver
        /// reads them.
        ///
        /// - Parameter fields: The fields of the payload.
        /// - Returns: The keys.
        func keys(in fields: [String: GeneratedContent]) -> [String] {
            let exact = names.filter { fields[$0] != nil }
            let respelled = names.map(VerbSynonyms.normalized).flatMap { name in
                fields.keys.filter { VerbSynonyms.normalized($0) == name }.sorted()
            }
            return (exact + respelled).reduce(into: []) { keys, key in
                if !keys.contains(key) {
                    keys.append(key)
                }
            }
        }
    }

    /// The tool, which tells the operation of a payload.
    private let tool: OperationTool<SessionsToolContext>

    /// The parameters of each operation, by its op string.
    private let parameters: [String: [Parameter]]

    /// Makes the reader of a tool.
    ///
    /// - Parameter tool: The tool of the operations.
    init(tool: OperationTool<SessionsToolContext>) {
        self.tool = tool
        parameters = Dictionary(
            tool.operationDescriptors.map { ($0.opString, Self.parameters(of: $0)) }, uniquingKeysWith: +)
    }

    /// The payload that the resolver reads.
    ///
    /// - Parameter arguments: The payload of the model, or that payload in one
    ///   `arguments` key.
    /// - Returns: The payload with the rules of this file in one `arguments`
    ///   key, or `arguments` with no change when it names no operation.
    func payload(of arguments: GeneratedContent) -> GeneratedContent {
        let content = OperationResolver.unwrappingArguments(arguments)
        guard case .structure(let given, _) = content.kind else {
            return arguments
        }
        var fields = given.filter { key, value in !(Self.isOpKey(key) && Self.isBlank(value)) }
        guard var opString = opString(of: fields) else {
            return fields.count == given.count ? arguments : Self.payload(of: fields)
        }
        fields = fields.filter { key, _ in !Self.isOpKey(key) }
        var read = read(fields, of: opString)
        if opString == ShowSession.opString, read[SessionNames.sessionKeyName].map(Self.isBlank) ?? true {
            opString = ListSessions.opString
            read[SessionNames.sessionKeyName] = nil
            read = self.read(read, of: opString)
        }
        read[OperationKeys.opFieldName] = GeneratedContent(opString)
        return Self.payload(of: read)
    }

    // MARK: - The retired operations

    /// The corrective of a call of an operation that is now a field of
    /// `edit session`, or `nil` for each other call.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The corrective, or `nil`.
    func retiredOpCorrective(of arguments: GeneratedContent) -> String? {
        let content = OperationResolver.unwrappingArguments(arguments)
        guard let op = OperationResolver.explicitOpString(of: content) else {
            return nil
        }
        let words = Self.words(of: op)
        return Self.retiredOps.first { retired in
            let name = Self.words(of: retired.name)
            return words == name || words == name + "s"
        }
        .map { SessionsToolText.retiredOp($0.name, field: $0.field) }
    }

    /// The operations that are now a field of `edit session`, each with the
    /// field and its value.
    private static let retiredOps = [
        (name: "pin session", field: "pinned true"),
        (name: "unpin session", field: "pinned false"),
        (name: "unarchive session", field: "archived false"),
    ]

    /// The words of an op in lower case, with no space, `_` or `-`: thus
    /// `pin session`, `pinSession` and `pin_session` are the same.
    ///
    /// - Parameter op: The op.
    /// - Returns: The words.
    private static func words(of op: String) -> String {
        VerbSynonyms.normalized(op.filter { !$0.isWhitespace })
    }

    // MARK: - The parameters

    /// Reads the fields of a call of one operation.
    ///
    /// - Parameters:
    ///   - fields: The fields of the payload, with no op.
    ///   - opString: The op string of the operation.
    /// - Returns: One field for each parameter that the call gives, under the
    ///   name of the parameter, and each field that names no parameter.
    private func read(_ fields: [String: GeneratedContent], of opString: String) -> [String: GeneratedContent] {
        let given = (parameters[opString] ?? []).map { (name: $0.name, keys: $0.keys(in: fields)) }
        let parameterKeys = Set(given.flatMap(\.keys))
        var read = fields.filter { key, _ in !parameterKeys.contains(key) }
        for (name, keys) in given {
            read[name] = Self.givenKey(among: keys, of: fields).flatMap { fields[$0] }
        }
        return read
    }

    /// The key of a parameter whose value counts: the first key with a value,
    /// else the first key.
    ///
    /// - Parameters:
    ///   - keys: The keys of the parameter.
    ///   - fields: The fields of the payload.
    /// - Returns: The key, or `nil` for no key.
    private static func givenKey(among keys: [String], of fields: [String: GeneratedContent]) -> String? {
        keys.first { key in fields[key].map { !isBlank($0) } ?? false } ?? keys.first
    }

    /// The parameters of an operation.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The parameters. The old name of the folder of `add session`
    ///   comes before its name.
    private static func parameters(of operation: OperationDescriptor) -> [Parameter] {
        operation.parameters.map { parameter in
            let names = [parameter.name] + parameter.aliases
            let isFolderOfAdd = operation.opString == AddSession.opString && names.contains(oldFolderKey)
            return Parameter(
                name: parameter.name,
                names: isFolderOfAdd ? [oldFolderKey] + names.filter { $0 != oldFolderKey } : names)
        }
    }

    /// The old key of the folder of `add session`.
    private static let oldFolderKey = "cwd"

    // MARK: - The operation

    /// Tells if a key is a spelling of the op key.
    ///
    /// - Parameter key: A key of the payload.
    /// - Returns: `true` for the op key.
    private static func isOpKey(_ key: String) -> Bool {
        VerbSynonyms.normalized(key) == OperationKeys.opFieldName
    }

    /// The op string of the operation that a call runs.
    ///
    /// A call with no op runs the operation that reads each of its keys. Two
    /// names of one parameter fit no operation. So a key with no value goes out
    /// before the match when another key of a parameter has the value.
    ///
    /// - Parameter fields: The fields of the payload, with no blank op.
    /// - Returns: The op string, or `nil` when the call names no operation.
    private func opString(of fields: [String: GeneratedContent]) -> String? {
        let content = OperationResolver.unwrappingArguments(Self.payload(of: fields))
        if let op = OperationResolver.explicitOpString(of: content) {
            return opString(named: op)
        }
        let hiddenBlanks = parameters.values.joined().flatMap { parameter in
            let keys = parameter.keys(in: fields)
            let blanks = keys.filter { fields[$0].map(Self.isBlank) ?? false }
            return blanks.count < keys.count ? blanks : []
        }
        let given = fields.filter { key, _ in !hiddenBlanks.contains(key) }
        return (try? tool.operation(for: Self.payload(of: given)))?.opString
    }

    /// The op string of the operation that an op names.
    ///
    /// An alias of a whole op (``SessionNames/opAliases``) names its target.
    ///
    /// A bare verb, for example `show`, fits a session and a share. It names
    /// the operation of a session, as it did before the share was a noun
    /// (D86).
    /// The resolver does not read an op of one word that has the verb and the
    /// noun, for example the name `showSessions` of code mode. Thus such an op
    /// is split at each place, until the two parts name an operation.
    ///
    /// - Parameter op: The op, as the model wrote it.
    /// - Returns: The op string, or `nil` when the op names no operation.
    private func opString(named op: String) -> String? {
        let words = Self.words(of: op)
        if let alias = SessionNames.opAliases.first(where: { Self.words(of: $0.key) == words }) {
            return alias.value
        }
        let splits = op.indices.dropFirst().lazy.map { index in "\(op[..<index]) \(op[index...])" }
        let bareVerb = op.contains(where: \.isWhitespace) ? [] : ["\(op) \(SessionNames.session.singular)"]
        let names = [[op], op.contains(where: \.isWhitespace) ? [] : Array(splits), bareVerb].joined()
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

    /// The key that a payload can be in.
    private static let wrapperKey = "arguments"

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
