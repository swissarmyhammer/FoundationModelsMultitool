// What the model tool `graphql` reads from one registry (M5 of the unified
// namespace; the half of Multitool, section 6).
//
// A `MultiTool.RegistryBundle` builds it with the bundle, so the description
// and the composed endpoint are made only when the registry changes: at the
// first mount, and at the swap of a staged registry at the submission
// boundary. A call reads the surface of the bundle that is current at its
// start.

import Foundation
import FoundationModelsExtras
import GraphQL
import ULID

extension MultiTool {
    /// What the model tool `graphql` and `tools.graphql` read from one registry: the description, the composed
    /// endpoint, the group set of the session, and the field checks of the host.
    struct GraphQLSurface: Sendable {
        /// The description of the tool: the contract and the map of the groups.
        let description: String

        /// The one endpoint `sah` over the groups of the registry, or the refusal of each call when the registry has
        /// no group or its groups do not compose one schema.
        let endpoint: Result<ComposedGraphQLEndpoint, UnifiedGraphQLRefusal>

        /// The groups that the session has: the groups of the registry.
        let sessionGroups: Set<String>

        /// The guard of each group that touches files, by the name of the group.
        let fileGuards: [String: PathGuard]

        /// The field checks of the host, for example the deny rules.
        let checks: [any GraphQLFieldCheck]

        /// The inner-call check of the host. When the host has no field check, it is the one check that can be asked
        /// about the files that a call of the model tool reaches.
        let innerCallCheck: InnerCallCheck?

        /// Makes the surface of a registry: it composes the groups and generates the description.
        ///
        /// - Parameter registry: The registry.
        init(registry: Registry) {
            let groups = registry.graphQLGroups
            description = UnifiedGraphQLTool.description(of: groups)
            endpoint = Self.endpoint(of: groups)
            sessionGroups = Set(groups.map(\.name))
            fileGuards = InnerCallPaths.guards(of: groups)
            checks = registry.graphQLFieldChecks
            innerCallCheck = registry.innerCallCheck
        }

        /// The name of the argument of the model tool that has the document.
        private static let queryArgument = "query"

        /// The folder hook of the gate: none. The caller of the tool is the agent of the session, and the session
        /// folder is its own folder, so no hook of a host checks it.
        private static let folderCheck: (any GroupFolderCheck)? = nil

        /// Composes the one endpoint of the groups.
        ///
        /// The endpoint has the gate ``ComposedGraphQLGate/refusingEachGroup``: each call states the gate of the call
        /// (``ComposedGraphQLEndpoint/with(session:gate:)``).
        ///
        /// - Parameter groups: The groups of the registry.
        /// - Returns: The endpoint, ``UnifiedGraphQLRefusal/noGroup`` for no group, or
        ///   ``UnifiedGraphQLRefusal/compositionFailed(_:)`` for groups that do not compose.
        private static func endpoint(
            of groups: [GraphQLCatalogGroup]
        ) -> Result<ComposedGraphQLEndpoint, UnifiedGraphQLRefusal> {
            guard !groups.isEmpty else {
                return .failure(.noGroup)
            }
            do {
                return .success(try ComposedGraphQLEndpoint(groups: groups, gate: .refusingEachGroup))
            } catch {
                return .failure(.compositionFailed(error))
            }
        }

        /// Runs one query or mutation document on the endpoint, with no viewer, the session of the tool context,
        /// and the gate of the call.
        ///
        /// The run stays in the task of the caller, so a package resolver reads `ToolContext.current`.
        ///
        /// - Parameters:
        ///   - query: The document.
        ///   - variables: The values of the variables of the document.
        ///   - operationName: The operation of the document to run, or `nil`.
        /// - Returns: The response as JSON text: the response of the endpoint, or the refusal of ``endpoint``.
        /// - Throws: An error that is not a GraphQL error, for example an error from the JSON encoder.
        func execute(query: String, variables: [String: Map], operationName: String?) async throws -> String {
            let composed: ComposedGraphQLEndpoint
            switch endpoint {
            case .success(let endpoint):
                composed = endpoint
            case .failure(let refusal):
                return try refusal.responseJSON()
            }
            let context = ToolContext.current
            let gate = ComposedGraphQLGate(
                checks: checks, isChildRun: context?.parentSessionID != nil, sessionGroups: sessionGroups,
                folderCheck: Self.folderCheck)
            let endpoint = composed.with(session: context?.sessionID.ulidString, gate: gate)
            let run: @Sendable () async throws -> String = {
                try await endpoint.execute(
                    query: query, variables: variables, operationName: operationName, viewer: nil)
            }
            // A field check asks about the reads in each group. A `tools.graphql` call of a snippet has the question
            // of its binding. A direct call of the tool with no field check asks the inner-call check here.
            guard checks.isEmpty, !ReadReach.isOpen, let innerCallCheck else {
                return try await run()
            }
            return try await Self.asking(
                innerCallCheck,
                about: DirectDocument(
                    query: query, variables: variables, operationName: operationName,
                    schema: composed.executableSchema, guards: fileGuards),
                during: run)
        }

        /// Runs a direct call of the model tool, and asks the inner-call check about its files: before the call
        /// about the files that the document names (``TouchedPaths``), and after it about the files that it reached,
        /// as the call `graphql`.
        ///
        /// - Parameters:
        ///   - check: The inner-call check of the host.
        ///   - document: The document of the call.
        ///   - run: The call.
        /// - Returns: The response of the call, or the response with the refusal of its reads.
        /// - Throws: An error that is not a GraphQL error.
        private static func asking(
            _ check: @escaping InnerCallCheck, about document: DirectDocument,
            during run: @Sendable () async throws -> String
        ) async throws -> String {
            let query = document.query
            let name = MultiTool.graphQLPath
            let gate = InnerCallGate(
                check: check, callName: InnerCallName(path: name, tool: name, op: name, identifierField: nil),
                logger: MultitoolTelemetry.Scope.current.logger)
            let redaction = SecretArgumentPaths.redaction(
                ofJSONText: ArgumentsObject.json([queryArgument: query]))
            // A mutation can change what each rule is about, so it has each fact.
            let facts = InnerCallFacts.graphQLFacts(of: ArgumentsObject.json([queryArgument: query])) { _ in [.read] }
            let questions = ReadQuestions()
            let paths: [String]
            do {
                paths = try await document.paths()
            } catch {
                return try GraphQLFieldDenial(code: UnreadablePaths.code, message: error.message).responseJSON()
            }
            let call = InnerCall(
                path: name, op: name, argumentsJSON: ArgumentsObject.json(redaction.text, reading: paths),
                facts: facts, hidesText: redaction.hidesText)
            questions.add(gate.question(about: call))
            do {
                if !paths.isEmpty {
                    try await gate.ask(call)
                }
                return try await ReadAccess.asking(check) {
                    try await ReadReach.asking(questions, during: run)
                }
            } catch let denied as InnerCallDenied {
                return try GraphQLFieldDenial(code: denied.code, message: denied.message).responseJSON()
            } catch let refusal as ReadReachRefusal {
                return try refusal.responseJSON()
            }
        }
    }
}

/// The document of a direct call of the model tool, with what the files that it names depend on.
private struct DirectDocument {
    /// The document.
    let query: String

    /// The values of the variables.
    let variables: [String: Map]

    /// The operation to run, or `nil`.
    let operationName: String?

    /// The schema that the document runs against, or `nil` when the groups compose none.
    let schema: GraphQLSchema?

    /// The guard of each group that touches files, by the name of the group.
    let guards: [String: PathGuard]

    /// The files that the document names (``TouchedPaths``).
    ///
    /// - Returns: The absolute paths.
    /// - Throws: ``UnreadablePaths``.
    func paths() async throws(UnreadablePaths) -> [String] {
        guard let schema else {
            return []
        }
        return try await TouchedPaths.paths(
            ofDocument: query, variables: variables, operationName: operationName, schema: schema, groups: guards)
    }
}
