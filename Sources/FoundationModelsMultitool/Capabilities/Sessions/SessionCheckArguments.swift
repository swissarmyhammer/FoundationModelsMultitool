// The session that a check of a host gets with a call of the `sessions` tool,
// and with a field of the `sessions` endpoint (card ^rcafsch).
//
// A deny rule can be limited to one session. It compares the session in the
// arguments of a check with its own session. So an id there must be proved, and
// an id that cannot be proved is never a reason to drop a rule:
//
// - A call that names no session, and that then acts on the caller session,
//   gets the id of the caller session.
// - A session id gets one form, the form of `ULID`.
// - A name that is not a session id (a short id, a slug) goes to
//   ``SessionCheckArguments/referenceKey``. The check then gets no session id,
//   so a rule that is limited to one session selects the call (fail closed).
// - A search whose text names a session with `@` reads about a session that
//   the check cannot prove, so the check gets no session id.
// - A call that has no session parameter gets no session id, also when its
//   caller wrote one.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import ULID

/// The arguments of a check, with each session that they name proved.
enum SessionCheckArguments {
    /// The key of the name of a session that is not a session id.
    static let referenceKey = "sessionReference"

    /// The key of the session of most operations.
    private static let idKey = "id"

    /// The key of the session of `read inbox` and of `read message`.
    private static var sessionIDKey: String { SessionsToolText.sessionIDParameter }

    /// The keys that name a session, in the tool and in the endpoint.
    private static let sessionKeys = NestedFieldProof.identityArguments

    /// The operations whose call with no `id` acts on the caller session.
    private static let callerOperations: Set<String> = [
        ReadSession.opString, ExportSession.opString, EditSession.opString, TagSession.opString,
        UntagSession.opString, ForkSession.opString, ShowShare.opString, AddShare.opString, EditShare.opString,
        RemoveShare.opString,
    ]

    /// The operations of the mutations whose absent `id` is the caller session.
    private static let callerMutations: Set<String> = [
        ForkSession.opString, AddShare.opString, EditShare.opString, RemoveShare.opString,
    ]

    /// The operations whose `id` is a session: ``callerOperations``, and the
    /// operations whose call with no `id` does not act on the caller session.
    private static let idOperations = callerOperations.union([
        ShowSession.opString, TrashSession.opString, RestoreSession.opString,
    ])

    /// The operations with no parameter that names a session.
    private static let sessionlessOperations: Set<String> = [ListSessions.opString, SearchSessions.opString]

    // MARK: - A call of the tool

    /// The arguments of the check of a call of the tool.
    ///
    /// - Parameters:
    ///   - opString: The op string of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, with the names of
    ///     the parameters of the operation.
    ///   - caller: The caller session, or `nil` for a call with none.
    /// - Returns: The arguments with each session proved. The arguments of an
    ///   operation that reads no session stay as they are.
    static func ofToolCall(_ opString: String, argumentsJSON: String, caller: ULID?) -> String {
        var arguments = ArgumentsObject.object(of: argumentsJSON)
        if opString == ReadInbox.opString {
            // `read inbox` has no parameter: it reads the inbox of the caller.
            removeSessions(from: &arguments)
            arguments[sessionIDKey] = caller?.ulidString
        } else if idOperations.contains(opString) {
            let written = sessionKeys.sorted().compactMap { arguments[$0] }.filter { !isBlank($0) }
            removeSessions(from: &arguments)
            if let name = written.first {
                // Two different names prove no session. Two names with other bytes are different, also when Swift
                // calls them equal.
                let isOne = written.allSatisfy { "\($0)".hasSameBytes(as: "\(name)") }
                prove(name, as: idKey, in: &arguments, isOne: isOne)
            } else if callerOperations.contains(opString) {
                arguments[idKey] = caller?.ulidString
            }
        } else if sessionlessOperations.contains(opString) {
            removeSessions(from: &arguments)
        } else {
            return argumentsJSON
        }
        return ArgumentsObject.json(arguments)
    }

    /// The arguments of the check of a mutation that takes an optional `id`,
    /// with the caller session as its `id` when the call gives none.
    ///
    /// The mutation acts on the caller session when it gets no `id`
    /// (``SessionsGraphContext/targetSession(_:of:)``), so each check, the
    /// field check and each check of a read that the mutation also does, must
    /// see that session as the session of the call, before the first check
    /// runs. A null `id` and a blank `id` are no `id` here: the endpoint reads
    /// a null as none, and refuses a blank one.
    ///
    /// - Parameters:
    ///   - opString: The op string of the first operation of the mutation.
    ///   - argumentsJSON: The arguments of the field, with the names of the
    ///     parameters of the operation.
    ///   - caller: The caller session, or `nil` for a call with none. The
    ///     endpoint then refuses a call with no `id`, so the arguments get no
    ///     session.
    /// - Returns: The arguments. Those of another operation, those that name a
    ///   session, and those of a call with no caller session stay as they are.
    static func ofCallerMutation(_ opString: String, argumentsJSON: String, caller: ULID?) -> String {
        guard callerMutations.contains(opString), let caller else {
            return argumentsJSON
        }
        var arguments = ArgumentsObject.object(of: argumentsJSON)
        guard arguments[idKey].map(isBlank) ?? true else {
            return argumentsJSON
        }
        arguments[idKey] = caller.ulidString
        return ArgumentsObject.json(arguments)
    }

    /// Tells if arguments name no session, not by an id and not by another
    /// name.
    ///
    /// - Parameter checked: The arguments of a check.
    /// - Returns: `true` for arguments with no session.
    static func namesNoSession(_ checked: String) -> Bool {
        sessions(in: checked).isEmpty && ArgumentsObject.object(of: checked)[referenceKey] == nil
    }

    /// Tells if the check of a call gets another session than the caller of
    /// the call wrote.
    ///
    /// - Parameters:
    ///   - checked: The arguments of the check (``ofToolCall(_:argumentsJSON:caller:)``).
    ///   - written: The arguments of the call.
    /// - Returns: `true` when a key that names a session has a value with other bytes.
    static func changesTheSession(_ checked: String, of written: String) -> Bool {
        let bytes = { (arguments: String) in sessions(in: arguments).mapValues { value in Array(value.utf8) } }
        return bytes(checked) != bytes(written)
    }

    /// The arguments of one read of the content that a call of the tool gives.
    ///
    /// - Parameters:
    ///   - readOperation: The op string of the read.
    ///   - checked: The arguments of the check of the call
    ///     (``ofToolCall(_:argumentsJSON:caller:)``).
    ///   - caller: The caller session, or `nil`.
    /// - Returns: The arguments in the names of the parameters of the read.
    static func ofRead(_ readOperation: String, ofCall checked: String, caller: ULID?) -> String {
        var arguments = ArgumentsObject.object(of: checked)
        switch readOperation {
        case ReadMessage.opString:
            return ReadMessage.argumentsJSON(ofSessionRead: checked)
        case ReadSession.opString:
            move(sessionIDKey, to: idKey, in: &arguments)
        case ReadInbox.opString:
            // The unread count of `show session` is a count of the inbox of the caller.
            removeSessions(from: &arguments)
            arguments[sessionIDKey] = caller?.ulidString
        case ShowSession.opString:
            // The senders of the messages are other sessions, which the arguments of the call do not name.
            removeSessions(from: &arguments)
        default:
            break
        }
        return ArgumentsObject.json(arguments)
    }

    // MARK: - A field of the endpoint

    /// The arguments of the check of a field of the `sessions` endpoint.
    ///
    /// - Parameters:
    ///   - opString: The op string of the first operation of the field.
    ///   - field: The field of the work: the name of a root field, or the
    ///     coordinate of a nested field, for example `Session.unreadCount`.
    ///   - argumentsJSON: The arguments of the field, in which each id of a
    ///     nested field is the id of its item (`NestedFieldProof`).
    /// - Returns: The arguments with each session proved, and with the session
    ///   under the name that the operation gives it.
    static func ofField(_ opString: String, field: String, argumentsJSON: String) -> String {
        var arguments = ArgumentsObject.object(of: argumentsJSON)
        if namesASessionInASearch(arguments) {
            removeSessions(from: &arguments)
            return ArgumentsObject.json(arguments)
        }
        let keys: Set<String>
        if idOperations.union([ReadSession.opString]).contains(opString) {
            move(sessionIDKey, to: idKey, in: &arguments)
            keys = sessionKeys
        } else if opString == ReadInbox.opString, field.contains(".") {
            // The `id` of a nested field of the inbox is the session of its item.
            move(idKey, to: sessionIDKey, in: &arguments)
            keys = sessionKeys
        } else if opString == ReadInbox.opString || opString == ReadMessage.opString {
            // The `id` of `read message`, and of the root field that marks a message read, is a message.
            keys = sessionKeys.subtracting([idKey])
        } else if opString == SearchSessions.opString {
            keys = sessionKeys.subtracting([idKey, sessionIDKey])
        } else {
            return argumentsJSON
        }
        for key in keys.sorted() {
            if let name = arguments.removeValue(forKey: key) {
                prove(name, as: key, in: &arguments, isOne: true)
            }
        }
        return ArgumentsObject.json(arguments)
    }

    /// Tells if the arguments are of a search whose text or filter names a
    /// session with `@`. Only a search has a `query`.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: `true` for such a search.
    private static func namesASessionInASearch(_ arguments: [String: Any]) -> Bool {
        guard arguments["query"] is String else {
            return false
        }
        return ["query", "filter"].compactMap { arguments[$0] as? String }.contains(where: namesASession)
    }

    /// Tells if a query text names a session.
    ///
    /// - Parameter text: The text of a query.
    /// - Returns: `true` for a text with an `@` term. A text that does not
    ///   parse names a session when it has an `@`.
    private static func namesASession(_ text: String) -> Bool {
        guard let query = try? SearchQuery(parsing: text, timeZone: .gmt) else {
            return text.contains("@")
        }
        return query.expression.terms.contains { term in
            if case .reference = term.test { true } else { false }
        }
    }

    // MARK: - The parts

    /// Puts a name of a session in the arguments: a session id in its one
    /// form, and each other name under ``referenceKey``.
    ///
    /// - Parameters:
    ///   - name: The name, as written.
    ///   - key: The key of a session id.
    ///   - arguments: The arguments.
    ///   - isOne: `false` when the call also wrote another name.
    private static func prove(_ name: Any, as key: String, in arguments: inout [String: Any], isOne: Bool) {
        guard isOne, let id = (name as? String).flatMap(SessionsToolInput.fullSessionID) else {
            arguments[referenceKey] = name
            return
        }
        arguments[key] = id.ulidString
    }

    /// Removes each key that names a session.
    ///
    /// - Parameter arguments: The arguments.
    private static func removeSessions(from arguments: inout [String: Any]) {
        for key in sessionKeys {
            arguments[key] = nil
        }
    }

    /// Gives a value another key, when the other key has no value.
    ///
    /// - Parameters:
    ///   - key: The key of the value.
    ///   - other: The new key.
    ///   - arguments: The arguments.
    private static func move(_ key: String, to other: String, in arguments: inout [String: Any]) {
        guard arguments[other] == nil, let value = arguments.removeValue(forKey: key) else {
            return
        }
        arguments[other] = value
    }

    /// The values of the keys that name a session.
    ///
    /// - Parameter argumentsJSON: The arguments as JSON.
    /// - Returns: The values that are not blank, by key.
    private static func sessions(in argumentsJSON: String) -> [String: String] {
        let arguments = ArgumentsObject.object(of: argumentsJSON)
        return Dictionary(
            uniqueKeysWithValues: sessionKeys.compactMap { key in
                arguments[key].flatMap { value in isBlank(value) ? nil : (key, "\(value)") }
            })
    }

    /// Tells if a value is no value: null, or a text with only space.
    ///
    /// - Parameter value: The value.
    /// - Returns: `true` for no value.
    private static func isBlank(_ value: Any) -> Bool {
        if value is NSNull {
            return true
        }
        return (value as? String).map { SessionsToolInput.nonBlank($0) == nil } ?? false
    }
}

extension GraphQLFieldWork {
    /// This work, when it is the work of a root field of the `sessions`
    /// endpoint that takes an optional `id`, with the caller session as its
    /// `id` when the call gives none
    /// (``SessionCheckArguments/ofCallerMutation(_:argumentsJSON:caller:)``).
    /// A nested field keeps its arguments: its `id` is the `id` of its item,
    /// and an item is not the caller session. A work of another endpoint stays
    /// as it is.
    ///
    /// - Parameter caller: The caller session, or `nil` for a call with none.
    /// - Returns: The work.
    func withCallerSession(_ caller: ULID?) -> GraphQLFieldWork {
        guard endpoint == SessionsGraph.endpointName, !field.contains(".") else {
            return self
        }
        return mappingArguments(
            { SessionCheckArguments.ofCallerMutation(operation.op, argumentsJSON: $0, caller: caller) },
            operation: operation, otherOperations: Array(operations.dropFirst()))
    }

    /// This work with each session of its arguments proved
    /// (``SessionCheckArguments/ofField(_:argumentsJSON:)``). A work of
    /// another endpoint stays as it is.
    var withProvedSessions: GraphQLFieldWork {
        guard endpoint == SessionsGraph.endpointName else {
            return self
        }
        return mappingArguments(
            { SessionCheckArguments.ofField(operation.op, field: field, argumentsJSON: $0) }, operation: operation,
            otherOperations: Array(operations.dropFirst()))
    }
}
