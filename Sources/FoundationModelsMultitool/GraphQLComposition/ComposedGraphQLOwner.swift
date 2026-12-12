// The one owner of the groups of a composed schema, and of the resolvers of
// the root field of each group.
//
// The GraphQL library keeps the object types of each schema that it builds
// for the life of the process: the `fields` thunk of each type holds the type
// map, and the type map holds the type. And the composed schemas of equal
// groups share one schema. So a resolver of the composed schema holds no group
// and no owner: it reads the owner from the context of the run
// (`GroupRunContext.owner`), and it reads the resolver of its group from the
// owner. The composed schema holds the owner. The close of the schema, or the
// release of its last holder, releases each group, and so the graph of each
// group.

import FoundationModelsExtras
import GraphQL
import Synchronization

/// The one owner of the groups of a composed schema, and of the resolver of the root field of each group.
///
/// Only the composed schema holds the owner for longer than a run. The resolvers on the types of the GraphQL library
/// read it from the context of each run, because the library keeps those types for the life of the process, and the
/// composed schemas of equal groups share them.
final class ComposedGraphQLOwner: Sendable {
    /// What the owner holds until the close.
    private struct Contents: Sendable {
        /// The groups, in the order of their names.
        let groups: [GraphQLCatalogGroup]

        /// The resolver of the root field of each group, by the root type, then by the name of the group.
        let delegations: [OperationType: [String: GraphQLFieldResolve]]
    }

    /// The contents, or `nil` after the close.
    private let contents: Mutex<Contents?>

    /// Makes the owner of some groups and of the resolvers of their root fields.
    ///
    /// - Parameters:
    ///   - groups: The groups, in the order of their names.
    ///   - delegations: The resolver of the root field of each group, by the root type, then by the name of the group.
    init(groups: [GraphQLCatalogGroup], delegations: [OperationType: [String: GraphQLFieldResolve]]) {
        contents = Mutex(Contents(groups: groups, delegations: delegations))
    }

    /// The groups, in the order of their names, or no group after the close.
    var groups: [GraphQLCatalogGroup] {
        contents.withLock { contents in contents?.groups ?? [] }
    }

    /// Gives the groups of one call, in the order of their names. A call reads them one time, so a close during the
    /// call does not change the groups that the call reads.
    ///
    /// - Returns: The groups.
    /// - Throws: ``ComposedGraphQLEndpointClosed`` after the close.
    func openGroups() throws(ComposedGraphQLEndpointClosed) -> [GraphQLCatalogGroup] {
        guard let groups = contents.withLock({ contents in contents?.groups }) else {
            throw ComposedGraphQLEndpointClosed()
        }
        return groups
    }

    /// Gives the resolver of the root field of one group in one root type.
    ///
    /// - Parameters:
    ///   - group: The name of the group, which is the name of its root field.
    ///   - operation: The root type.
    /// - Returns: The resolver.
    /// - Throws: ``ComposedGraphQLEndpointClosed`` after the close, and `INTERNAL` when the owner has no resolver of
    ///   the group in the root type.
    func delegation(of group: String, in operation: OperationType) throws -> GraphQLFieldResolve {
        guard let contents = contents.withLock({ contents in contents }) else {
            throw ComposedGraphQLEndpointClosed()
        }
        guard let resolve = contents.delegations[operation]?[group] else {
            throw GraphQLToolkitError.internalFailure(
                detail: "The composed schema has no resolver of the group \(group) in \(operation.rawValue).")
        }
        return resolve
    }

    /// Releases each group and each resolver. A call after the close gives ``ComposedGraphQLEndpointClosed``.
    func close() {
        contents.withLock { contents in contents = nil }
    }
}

/// The error of a call on a composed endpoint after its close: the host closed the endpoint at the end of its
/// session, so no group of the endpoint can run.
public struct ComposedGraphQLEndpointClosed: CodedError, Equatable {
    /// The code of the error.
    public static let closedCode = "ENDPOINT_CLOSED"

    /// Makes the error.
    public init() {}

    /// The code of the error: ``closedCode``.
    public var code: String {
        Self.closedCode
    }

    /// What is wrong, and what the caller can do.
    public var message: String {
        "This GraphQL endpoint is closed, because its session ended. No group of it can run. "
            + "Send the document to the endpoint of an open session."
    }
}
