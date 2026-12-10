// The doctor of the one GraphQL endpoint `sah` (card 01M9BDR3H9VS8RSRT0CRZVW336;
// ACPAgent need B). The doctor runs in a process of its own, with no agent, no
// session and no model. It composes the static SDL of the groups through
// `ComposedGraphQLEndpoint(groups:gate:)`, the same path as the endpoint of the
// host, and it gives the Extras `HealthCheck` rows of the result. It closes
// the endpoint that it composes, so the check keeps no group.

import FoundationModelsExtras

/// A group that the host left out of the endpoint `sah`, with the reason. Only the host knows that the package of a
/// group did not load, so the host gives these groups to the doctor.
public struct LeftOutGraphQLGroup: Hashable, Sendable {
    /// The name of the group, for example `skills`.
    public let name: String

    /// Why the host left the group out, for example `the package FoundationModelsSkills did not load`.
    public let reason: String

    /// Makes a group that the host left out.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - reason: Why the host left the group out.
    public init(name: String, reason: String) {
        self.name = name
        self.reason = reason
    }
}

/// The doctor component of the endpoint `sah`: it composes the groups and gives one `HealthCheck` row for each
/// finding.
///
/// - When the composition fails, one ``HealthStatus/error`` row named `sah` gives the text of the
///   ``GraphQLCompositionError``, and no group gets a pass.
/// - When the composition works, each group gets one ``HealthStatus/ok`` row with its name, its scope, its owner and
///   its version, in the order of ``ComposedGraphQLEndpoint/wireGroups``.
/// - Each group that the host left out gets one ``HealthStatus/warning`` row with its reason, after the other rows.
///
/// A host puts the component in its `DoctorRunner`, or calls ``healthChecks(groups:leftOutGroups:)`` itself.
public struct ComposedGraphQLDoctor: Doctorable {
    /// The group of each finding of this component.
    public static let category = "graphql"

    /// What this component is called in the doctor report.
    public let doctorName = ComposedGraphQLDoctor.category

    /// The group of the findings of this component.
    public let doctorCategory = ComposedGraphQLDoctor.category

    /// The groups to compose: the groups of the host and the session groups.
    public let groups: [GraphQLCatalogGroup]

    /// The groups that the host left out.
    public let leftOutGroups: [LeftOutGraphQLGroup]

    /// Makes the component over the groups of a host.
    ///
    /// - Parameters:
    ///   - groups: The groups to compose, in any order.
    ///   - leftOutGroups: The groups that the host left out, with the reason of each one.
    public init(groups: [GraphQLCatalogGroup], leftOutGroups: [LeftOutGraphQLGroup]) {
        self.groups = groups
        self.leftOutGroups = leftOutGroups
    }

    /// Composes the groups and gives the rows of the result (``healthChecks(groups:leftOutGroups:)``).
    ///
    /// - Returns: The rows.
    public func runHealthChecks() async -> [HealthCheck] {
        Self.healthChecks(groups: groups, leftOutGroups: leftOutGroups)
    }

    /// Composes the groups through ``ComposedGraphQLEndpoint/init(groups:gate:)`` and gives the rows of the result.
    /// The function closes the endpoint that it composes before it returns.
    ///
    /// - Parameters:
    ///   - groups: The groups to compose, in any order.
    ///   - leftOutGroups: The groups that the host left out, with the reason of each one.
    /// - Returns: One error row for a composition that fails, or one pass for each group; then one warning for each
    ///   group that the host left out, in the order of `leftOutGroups`.
    public static func healthChecks(groups: [GraphQLCatalogGroup], leftOutGroups: [LeftOutGraphQLGroup])
        -> [HealthCheck]
    {
        compositionChecks(of: groups) + leftOutGroups.map(leftOutCheck(of:))
    }

    /// Composes the groups, and gives the error of the composition or the pass of each group.
    ///
    /// - Parameter groups: The groups to compose.
    /// - Returns: One error row, or one pass for each group in the order of the names.
    private static func compositionChecks(of groups: [GraphQLCatalogGroup]) -> [HealthCheck] {
        let endpoint: ComposedGraphQLEndpoint
        do {
            endpoint = try ComposedGraphQLEndpoint(groups: groups, gate: compositionGate)
        } catch {
            return [compositionErrorCheck(of: error)]
        }
        defer { endpoint.close() }
        return endpoint.wireGroups.map(passCheck(of:))
    }

    /// The gate of the endpoint that the doctor composes. The doctor runs no document on it, and the gate fails
    /// closed if a call ever did: the session has no group, so each group selection gives `UNKNOWN_GROUP`.
    private static let compositionGate = ComposedGraphQLGate(
        checks: [], isChildRun: false, sessionGroups: [], folderCheck: nil)

    /// Gives the error row of a composition that fails.
    ///
    /// - Parameter error: The refusal of the composer.
    /// - Returns: The error row, named for the endpoint `sah`.
    private static func compositionErrorCheck(of error: GraphQLCompositionError) -> HealthCheck {
        .error(
            name: ComposedGraphQLEndpoint.oneEndpointName,
            message: error.description,
            fix: "Correct the GraphQL catalog groups that the message names, then run the doctor again.",
            category: category)
    }

    /// Gives the pass of one group of a composition that works.
    ///
    /// - Parameter group: The entry of the group.
    /// - Returns: The pass, named for the group.
    private static func passCheck(of group: ComposedGraphQLWireGroup) -> HealthCheck {
        .ok(
            name: group.name,
            message: "The group \(group.name) composes into the endpoint \(ComposedGraphQLEndpoint.oneEndpointName): "
                + "scope \(group.scope.rawValue), owner \(group.owner), version \(group.version).",
            category: category)
    }

    /// Gives the warning of one group that the host left out.
    ///
    /// - Parameter group: The group that the host left out.
    /// - Returns: The warning, named for the group.
    private static func leftOutCheck(of group: LeftOutGraphQLGroup) -> HealthCheck {
        .warning(
            name: group.name,
            message: "The group \(group.name) is left out of the endpoint \(ComposedGraphQLEndpoint.oneEndpointName): "
                + "\(group.reason).",
            fix: "Correct the cause that the message names, then start the host again so that it loads the group.",
            category: category)
    }
}
