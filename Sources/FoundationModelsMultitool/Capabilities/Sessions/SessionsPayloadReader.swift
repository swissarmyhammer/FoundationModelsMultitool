// The one step that reads the payload of a `sessions` call before the resolver
// of the operations reads it (TestudoApp D250, D86).
//
// It finds the operation that the payload names, and writes its op string. It
// has four rules:
//
// - An op that the tool had before and that is now a field of `edit session`
//   (`pin session` and `unpin session`) gives a
//   corrective that names `edit session` with that field. No alias can add a
//   fixed field, and a hidden operation is not permitted, so the call changes
//   nothing (TestudoApp D250). `read inbox`, which the tool had before the
//   messages came in pages, gives a corrective that names the field
//   `messages` with the filter `not:read` and `edit message` with `upTo`.
// - A filter field that `list sessions` had, for example `tag`, gives a
//   corrective that names its term of the query text in `filter`. The
//   operation tool would ignore the field, and the list would hold each
//   session.
// - A bare verb, for example `show` or `start`, names the operation of a
//   session, as it did before the share was a noun (D86). An op of one word
//   that has the verb and the noun is split.
// - An alias of a whole op, for example `unshare session` for `remove share`,
//   runs its target (``SessionNames/opAliases``). The resolver maps a verb and
//   a noun one at a time, so it cannot read such an alias.
//
// This step does not read the parameters. The resolver of Extras reads each
// spelling of a parameter with `ParameterReader.read(_:for:)`: a key with no
// value (null, or a text with only space) never hides another spelling that
// has a value, and two different values give the conflict. An empty list is a
// value: `tags: []` of `edit session` removes each tag.
//
// `ParameterReader.payload(of:)` of Extras reads the payload first: it reads a
// JSON text as its object, removes a blank op and the nulls next to the
// `arguments` wrapper, takes the payload out of the wrapper, and removes each
// blank op in each spelling of `op`. The resolver of Extras infers the
// operation of a call with no op past a key with no value. This step does not
// do these again. The operation tool of Extras gives the first page of
// `list sessions` for `show session` with no `id`, and the show refuses a blank
// `id`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// Reads the payload of a call of the `sessions` tool, and gives the payload
/// for the resolver of the operations.
struct SessionsPayloadReader: Sendable {
    /// The tool, which tells the operation of a payload.
    private let tool: OperationTool<SessionsToolContext>

    /// Makes the reader of a tool.
    ///
    /// - Parameter tool: The tool of the operations.
    init(tool: OperationTool<SessionsToolContext>) {
        self.tool = tool
    }

    /// The payload that the resolver reads.
    ///
    /// - Parameter arguments: The payload of the model, or that payload in one
    ///   `arguments` key or in a JSON text.
    /// - Returns: The payload with the op string of its operation in one
    ///   `arguments` key, or `arguments` with no change when it names no
    ///   operation.
    func payload(of arguments: GeneratedContent) -> GeneratedContent {
        guard case .structure(let given, _) = ParameterReader.payload(of: arguments).kind,
            let opString = opString(of: given)
        else {
            return arguments
        }
        var fields = given.filter { key, _ in !Self.isOpKey(key) }
        fields[OperationKeys.opFieldName] = GeneratedContent(opString)
        return Self.payload(of: fields)
    }

    /// The op string of the operation that a payload names: the op of the
    /// payload through the rules of this file, or the operation that the keys
    /// of a payload with no op choose.
    ///
    /// - Parameter arguments: The payload of the model, or that payload in one
    ///   `arguments` key or in a JSON text.
    /// - Returns: The op string, or `nil` when the payload names no operation.
    func namedOpString(of arguments: GeneratedContent) -> String? {
        guard case .structure(let given, _) = ParameterReader.payload(of: arguments).kind else {
            return nil
        }
        return opString(of: given)
    }

    // MARK: - The retired forms

    /// The corrective of a call in a form that the tool had before: an
    /// operation that is now a field of `edit session`, `read inbox`, or a
    /// `list sessions` with an old filter field.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The corrective, or `nil` for each other call.
    func retiredFormCorrective(of arguments: GeneratedContent) -> String? {
        retiredOpCorrective(of: arguments) ?? retiredListFilterCorrective(of: arguments)
    }

    /// The corrective of a `list sessions` call with an old filter field that
    /// has a value, or `nil` for each other call.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The corrective, or `nil`.
    private func retiredListFilterCorrective(of arguments: GeneratedContent) -> String? {
        guard namedOpString(of: arguments) == ListSessions.opString,
            case .structure(let given, _) = ParameterReader.payload(of: arguments).kind
        else {
            return nil
        }
        let fields = given.keys.sorted().compactMap { key -> (name: String, queryForm: String)? in
            guard let value = given[key], !Self.isBlank(value),
                let queryForm = Self.retiredListFilters[OperationKeys.normalized(key)]
            else {
                return nil
            }
            return (key, queryForm)
        }
        guard !fields.isEmpty else {
            return nil
        }
        return SessionsToolText.corrective(
            for: SessionsRefusal(.invalidQuery, SessionsToolText.retiredListFilters(fields)))
    }

    /// The filter fields that `list sessions` had, each with each name that a
    /// call could write and the query form that takes its place, by the
    /// normalized name.
    private static let retiredListFilters: [String: String] = Dictionary(
        uniqueKeysWithValues: [
            (["cwd"], "filter workingDirectory:<absolute path>"),
            (["agent", "agentId"], "filter agent:<id>"),
            (["tag"], "filter #<tag>"),
            (["kind"], "filter kind:<root, subagent or fork>"),
            (["state"], "filter state:<working, needsInput or idle>, or filter is:trashed for the Trash"),
            (["parent", "parentId"], "filter parentID:<id>"),
            (["startedBy", "startedById"], "filter startedBy:<id>"),
            (["includeRecorded"], "no filter: the list holds each session, live and recorded"),
        ].flatMap { names, queryForm in names.map { (OperationKeys.normalized($0), queryForm) } })

    // MARK: - The retired operations

    /// The corrective of a call of an operation that the tool had before (an
    /// operation that is now a field of `edit session`, and `read inbox`), or
    /// `nil` for each other call.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The corrective, or `nil`.
    func retiredOpCorrective(of arguments: GeneratedContent) -> String? {
        guard let op = OperationResolver.explicitOpString(of: ParameterReader.payload(of: arguments)) else {
            return nil
        }
        let words = Self.words(of: op)
        return Self.retiredOps.first { retired in
            let name = Self.words(of: retired.name)
            return words == name || words == name + "s"
        }
        .map(\.corrective)
    }

    /// The operations that the tool had before, each with its corrective. An
    /// operation that is now a field of `edit session` names the field and its
    /// value.
    private static let retiredOps = [
        (name: "pin session", corrective: SessionsToolText.retiredOp("pin session", field: "pinned true")),
        (name: "unpin session", corrective: SessionsToolText.retiredOp("unpin session", field: "pinned false")),
        (name: "read inbox", corrective: SessionsToolText.retiredReadInbox),
    ]

    /// The words of an op in lower case, with no space, `_` or `-`: thus
    /// `pin session`, `pinSession` and `pin_session` are the same.
    ///
    /// - Parameter op: The op.
    /// - Returns: The words.
    private static func words(of op: String) -> String {
        OperationKeys.normalized(op.filter { !$0.isWhitespace })
    }

    // MARK: - The operation

    /// Tells if a key is a spelling of the op key.
    ///
    /// - Parameter key: A key of the payload.
    /// - Returns: `true` for the op key.
    private static func isOpKey(_ key: String) -> Bool {
        OperationKeys.normalized(key) == OperationKeys.opFieldName
    }

    /// The op string of the operation that a call runs.
    ///
    /// A call with no op runs the operation that the resolver of Extras
    /// infers from its keys.
    ///
    /// - Parameter fields: The fields of the payload, out of its wrapper and
    ///   with no blank op.
    /// - Returns: The op string, or `nil` when the call names no operation.
    private func opString(of fields: [String: GeneratedContent]) -> String? {
        if let op = OperationResolver.explicitOpString(of: Self.object(of: fields)) {
            return opString(named: op)
        }
        return resolvedOpString(of: Self.payload(of: fields))
    }

    /// The op string of the operation that the resolver of Extras gives for a
    /// payload. An operation that is in GraphQL only is not in the model view,
    /// so the resolver refuses it with its op string; a host still runs it with
    /// `perform`, and the rules of this file hold for it too.
    ///
    /// - Parameter payload: The payload.
    /// - Returns: The op string, or `nil` when the payload names no operation.
    private func resolvedOpString(of payload: GeneratedContent) -> String? {
        do throws(OperationError) {
            return try tool.operation(for: payload).opString
        } catch {
            guard case .graphQLOnlyOperation(let opString, _) = error else {
                return nil
            }
            return opString
        }
    }

    /// The op string of the operation that an op names.
    ///
    /// An alias of a whole op (``SessionNames/opAliases``) names its target,
    /// also as the bare verb, for example `delete` for `delete session`.
    ///
    /// A bare verb, for example `show`, fits a session and a share. It names
    /// the operation of a session, as it did before the share was a noun
    /// (D86), so the verb with the noun `session` comes first: `remove` is
    /// `trash session`, not `remove share`.
    /// The resolver does not read an op of one word that has the verb and the
    /// noun, for example the name `showSessions` of code mode. Thus such an op
    /// is split at each place, until the two parts name an operation.
    ///
    /// - Parameter op: The op, as the model wrote it.
    /// - Returns: The op string, or `nil` when the op names no operation.
    private func opString(named op: String) -> String? {
        let splits = op.indices.dropFirst().lazy.map { index in "\(op[..<index]) \(op[index...])" }
        let bareVerb = op.contains(where: \.isWhitespace) ? [] : ["\(op) \(SessionNames.session.singular)"]
        let names = [bareVerb, [op], op.contains(where: \.isWhitespace) ? [] : Array(splits)].joined()
        return names.lazy
            .compactMap { name in
                Self.aliasedOpString(of: name)
                    ?? resolvedOpString(of: Self.payload(of: [OperationKeys.opFieldName: GeneratedContent(name)]))
            }
            .first
    }

    /// The target of an alias of a whole op (``SessionNames/opAliases``).
    ///
    /// - Parameter op: The op, in any spelling.
    /// - Returns: The op string of the target, or `nil` when `op` is no such
    ///   alias.
    private static func aliasedOpString(of op: String) -> String? {
        let given = words(of: op)
        return SessionNames.opAliases.first { words(of: $0.key) == given }?.value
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
        GeneratedContent(kind: .structure(properties: [wrapperKey: object(of: fields)], orderedKeys: [wrapperKey]))
    }

    /// The object of some fields, with the keys in sorted order.
    ///
    /// - Parameter fields: The fields.
    /// - Returns: The object.
    private static func object(of fields: [String: GeneratedContent]) -> GeneratedContent {
        GeneratedContent(kind: .structure(properties: fields, orderedKeys: fields.keys.sorted()))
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
