// `ReadAccess` — the questions to the checks of the host about a read that the
// answer of a running call can show (cards ^xybq31d and ^fhcd3k2).
//
// The checks of the host run before a call, with the operation of the call. An
// answer can then show what another read gives: a reference that names more
// than one session answers with each match, whose title `show session` gives,
// and an edit answers with lines of its file, which `read file` gives. So the
// call asks each check of the host about that read, and shows the content only
// when each check allows it. A denial does not stop the call.
//
// Each door of a call binds the questions of its checks around the work of the
// call: a direct call of the `sessions` tool or of the `files` tool with a
// check, a call inside a snippet, and a run of the composed GraphQL schema,
// also through the composed endpoint. A call of a host with no check has no
// question, so it shows each thing that its viewer can see.

import Foundation
import FoundationModelsExtras

/// The questions about a read that the checks of the host answer for the
/// running call.
enum ReadAccess {
    /// One read that the answer of a call can show.
    struct Request: Sendable {
        /// The path of the verb of the read in a snippet.
        let path: String

        /// The name of the tool that declares the operation of the read.
        let toolName: String

        /// The operation of the read.
        let operation: OperationDescriptor

        /// The name of the endpoint that has the field of the read.
        let endpoint: String

        /// The field of the endpoint that gives what the read gives.
        let field: String

        /// The path of that field in the one namespace.
        let groupPath: String

        /// The arguments of the read as JSON, in the names of the parameters of
        /// ``operation``.
        let argumentsJSON: String
    }

    /// Asks one check of the host about one read: `true` when the check allows
    /// it.
    typealias Question = @Sendable (_ request: Request) async -> Bool

    /// The questions of the checks that see the running call.
    @TaskLocal private static var questions: [Question] = []

    /// Tells if a check of the host already sees the running call: a call of a snippet has the question of its
    /// binding.
    static var isAsking: Bool {
        !questions.isEmpty
    }

    /// Tells if the answer of the running call can show what a read gives.
    ///
    /// - Parameter request: The read.
    /// - Returns: `true` when each check allows it, also when no check sees the
    ///   call.
    static func allows(_ request: Request) async -> Bool {
        for question in questions {
            guard await question(request) else {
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
            { request in
                let call = InnerCall(
                    path: request.path, op: request.operation.opString, argumentsJSON: request.argumentsJSON,
                    facts: InnerCallFacts.facts(of: request.operation), operation: request.operation)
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
            { request in
                let work = GraphQLFieldWork(
                    endpoint: request.endpoint, field: request.field,
                    operation: GraphQLFieldOperation(tool: request.toolName, descriptor: request.operation),
                    fieldArgumentsJSON: request.argumentsJSON, rootArgumentsJSON: request.argumentsJSON,
                    viewer: viewer, groupPath: request.groupPath)
                for check in checks {
                    guard await check.check(work) == nil else {
                        return false
                    }
                }
                return true
            }, during: work)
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
