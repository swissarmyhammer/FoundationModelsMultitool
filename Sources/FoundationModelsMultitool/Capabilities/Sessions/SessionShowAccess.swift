// `SessionShowAccess` — which sessions the answer of a running call can show
// (card ^xybq31d).
//
// The checks of the host run before a call, with the arguments of the call. An
// answer can then be about sessions that no argument names: a reference that
// names more than one session answers with each match. The title and the folder
// of a match are what `show session` gives. So the call asks each check of the
// host about `show session` of that match, and shows them only when each check
// allows it.
//
// Each door of a call binds the questions of its checks around the work of the
// call: a direct call of the `sessions` tool, a call inside a snippet, and a
// run of the composed GraphQL schema, also through the composed endpoint. A
// call of a host with no check has no question, so it shows each session that
// its viewer can see.

import Foundation
import FoundationModelsExtras
import ULID

/// The questions about `show session` that the checks of the host answer for
/// the running call.
enum SessionShowAccess {
    /// Asks one check of the host about `show session` of one session: `true`
    /// when the check allows it.
    typealias Question = @Sendable (_ session: ULID) async -> Bool

    /// The questions of the checks that see the running call.
    @TaskLocal private static var questions: [Question] = []

    /// Tells if the running call can show a session as `show session` does.
    ///
    /// - Parameter session: The session.
    /// - Returns: `true` when each check allows it, also when no check sees the
    ///   call.
    static func canShow(_ session: ULID) async -> Bool {
        for question in questions {
            guard await question(session) else {
                return false
            }
        }
        return true
    }

    /// Runs the work of a call that the inner-call check of the host sees.
    ///
    /// - Parameters:
    ///   - check: The check of the host.
    ///   - work: The work of the call.
    /// - Returns: The result of the work.
    /// - Throws: The error of the work.
    static func asking<Value: Sendable>(
        _ check: @escaping InnerCallCheck, during work: @Sendable () async throws -> Value
    ) async throws -> Value {
        try await adding(
            { session in
                let call = InnerCall(
                    path: showPath, op: ShowSession.opString, argumentsJSON: arguments(of: session),
                    facts: InnerCallFacts.facts(of: showDescriptor), operation: showDescriptor)
                if case .deny = await check(call) {
                    return false
                }
                return true
            }, during: work)
    }

    /// Runs the work of a call that the field checks of the host see.
    ///
    /// - Parameters:
    ///   - checks: The field checks of the host. With none, the work runs with
    ///     no new question.
    ///   - viewer: The client of the call, or `nil` for the agent.
    ///   - work: The work of the call.
    /// - Returns: The result of the work.
    /// - Throws: The error of the work.
    static func asking<Value: Sendable>(
        _ checks: [any GraphQLFieldCheck], viewer: GraphQLViewer?, during work: @Sendable () async throws -> Value
    ) async throws -> Value {
        guard !checks.isEmpty else {
            return try await work()
        }
        return try await adding(
            { session in
                let work = GraphQLFieldWork(
                    endpoint: SessionsGraph.endpointName, field: showField,
                    operation: showOperation,
                    argumentsJSON: arguments(of: session), viewer: viewer, groupPath: showGroupPath)
                for check in checks {
                    guard await check.check(work) == nil else {
                        return false
                    }
                }
                return true
            }, during: work)
    }

    /// The path of the verb that shows a session in a snippet.
    private static let showPath = "sessions.show"

    /// The root field of the endpoint that shows a session.
    private static let showField = "session"

    /// The path of that field in the one namespace.
    private static let showGroupPath = "query.sessions.show"

    /// The declaration of `show session`, from the `sessions` tool over an
    /// empty directory, which runs no operation.
    private static let showDescriptor = GraphQLToolFieldMarks.descriptor(
        ShowSession.opString,
        of: GraphQLToolFieldMarks.describingTool {
            try SessionsTool.makeOperationTool(context: SessionsToolContext(directory: InMemorySessionDirectory()))
        })

    /// `show session` as the operation of a field.
    private static let showOperation = GraphQLFieldOperation(tool: SessionsTool.toolName, descriptor: showDescriptor)

    /// The arguments of `show session` of one session.
    ///
    /// - Parameter session: The session.
    /// - Returns: The arguments as JSON.
    private static func arguments(of session: ULID) -> String {
        ArgumentsObject.json(["id": session.ulidString])
    }

    /// Runs work with one more question.
    ///
    /// - Parameters:
    ///   - question: The question.
    ///   - work: The work.
    /// - Returns: The result of the work.
    /// - Throws: The error of the work.
    private static func adding<Value: Sendable>(
        _ question: @escaping Question, during work: @Sendable () async throws -> Value
    ) async throws -> Value {
        try await $questions.withValue(questions + [question]) { try await work() }
    }
}
