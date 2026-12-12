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
    /// endpoint, and the group set of the session.
    struct GraphQLSurface: Sendable {
        /// The description of the tool: the contract and the map of the groups.
        let description: String

        /// The one endpoint `sah` over the groups of the registry, or the refusal of each call when the registry has
        /// no group or its groups do not compose one schema.
        let endpoint: Result<ComposedGraphQLEndpoint, UnifiedGraphQLRefusal>

        /// The door of the tool `graphql`: it admits each document against the SDL of ``endpoint``, and builds the
        /// schema one time for the registry.
        let door: GraphQLToolDoor

        /// The groups that the session has: the groups of the registry.
        let sessionGroups: Set<String>

        /// The SDL that the door reads when ``endpoint`` is a refusal: a registry with no schema. The door admits the
        /// document against it, and the refusal of ``endpoint`` is the answer.
        private static let noSchemaSource = "type Query { noGroup: Boolean }"

        /// Makes the surface of a registry: it composes the groups and generates the description.
        ///
        /// - Parameter registry: The registry.
        init(registry: Registry) {
            let groups = registry.graphQLGroups
            description = UnifiedGraphQLTool.description(of: groups)
            endpoint = Self.endpoint(of: groups)
            door = GraphQLToolDoor(schemaSource: (try? endpoint.get().schema) ?? Self.noSchemaSource)
            sessionGroups = Set(groups.map(\.name))
        }

        /// Composes the one endpoint of the groups.
        ///
        /// The endpoint has the gate ``ComposedGraphQLGate.refusingEachGroup``: each call states the gate of the call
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
            let gate = ComposedGraphQLGate(sessionGroups: sessionGroups)
            let endpoint = composed.with(session: context?.sessionID.ulidString, gate: gate)
            return try await endpoint.execute(
                query: query, variables: variables, operationName: operationName, viewer: nil)
        }
    }
}
