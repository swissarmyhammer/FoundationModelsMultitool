// What the model tool `graphql` reads from one registry (M5 of the unified
// namespace; the half of Multitool, section 6).
//
// A `MultiTool.RegistryBundle` builds it with the bundle, so the description
// and the composed endpoint are made only when the registry changes: at the
// first mount, and at the swap of a staged registry at the submission
// boundary. A call reads the surface of the bundle that is current at its
// start.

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

        /// The field checks of the host, for example the deny rules.
        let checks: [any GraphQLFieldCheck]

        /// Makes the surface of a registry: it composes the groups and generates the description.
        ///
        /// - Parameter registry: The registry.
        init(registry: Registry) {
            let groups = registry.graphQLGroups
            description = UnifiedGraphQLTool.description(of: groups)
            sessionGroups = Set(groups.map(\.name))
            checks = registry.graphQLFieldChecks
            endpoint = Self.endpoint(
                of: groups,
                gate: ComposedGraphQLGate(
                    checks: checks, isChildRun: false, sessionGroups: sessionGroups, folderCheck: Self.folderCheck))
        }

        /// The folder hook of the gate: none. The caller of the tool is the agent of the session, and the session
        /// folder is its own folder, so no hook of a host checks it.
        private static let folderCheck: (any GroupFolderCheck)? = nil

        /// Composes the one endpoint of the groups.
        ///
        /// - Parameters:
        ///   - groups: The groups of the registry.
        ///   - gate: The gate of the endpoint: the gate of a root run. Each call replaces it with the gate of the
        ///     call (``ComposedGraphQLEndpoint/with(session:gate:)``).
        /// - Returns: The endpoint, ``UnifiedGraphQLRefusal/noGroup`` for no group, or
        ///   ``UnifiedGraphQLRefusal/compositionFailed(_:)`` for groups that do not compose.
        private static func endpoint(
            of groups: [GraphQLCatalogGroup], gate: ComposedGraphQLGate
        ) -> Result<ComposedGraphQLEndpoint, UnifiedGraphQLRefusal> {
            guard !groups.isEmpty else {
                return .failure(.noGroup)
            }
            do {
                return .success(try ComposedGraphQLEndpoint(groups: groups, gate: gate))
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
            return try await composed.with(session: context?.sessionID.ulidString, gate: gate).execute(
                query: query, variables: variables, operationName: operationName, viewer: nil)
        }
    }
}
