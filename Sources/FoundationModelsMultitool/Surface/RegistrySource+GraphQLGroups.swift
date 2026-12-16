// The GraphQL catalog groups of a `MultiTool.RegistrySource` — M2 of the
// unified namespace (Extras SHARED-SURFACES, "The unified namespace", part 5;
// the half of Multitool, sections 1 and 3).
//
// A group is one field of the root `Query` and of the root `Mutation` of the
// one GraphQL namespace of the host. `buildRegistry()` reads the groups of
// the capabilities beside their endpoints, before the expansion into verbs,
// and the groups of the host that have no tool
// (`Builder.withGraphQLGroup(_:)`), and puts them in `Registry.graphQLGroups`.
// The endpoints stay: this file adds the groups beside them.

import FoundationModelsExtras

extension MultiTool.RegistrySource {
    /// One GraphQL catalog group, with the capability or the host that gave it.
    struct OwnedGroup {
        /// The text that names the capability, or the host, in an error
        /// message, for example "the capability `skills`".
        let owner: String

        /// The group.
        let group: GraphQLCatalogGroup

        /// The endpoint that the group gives for a call with no session. Two
        /// groups of one name with the same instance here are one group.
        let endpoint: any GraphQLEndpoint
    }

    /// The text that names a group of the host in an error message: a group
    /// that `Builder.withGraphQLGroup(_:)` recorded, with no tool.
    static let hostGroupOwner = "the host (`withGraphQLGroup(_:)`)"

    /// The GraphQL catalog groups of every capability, in capability order,
    /// and then the groups of the host that have no tool, in the order of
    /// their registration, each with its owner.
    ///
    /// The groups of the capabilities are read from ``registrations``, before
    /// the expansion replaces each operation tool with its verbs. The groups
    /// of the host come from ``hostGroups``.
    ///
    /// - Returns: the groups: the groups of the capabilities, then the groups
    ///   of the host.
    func ownedGroups() -> [OwnedGroup] {
        let ofCapabilities = registrations.flatMap { registration -> [OwnedGroup] in
            guard case .capability(let capability) = registration else { return [] }
            let owner = Self.owner(of: capability)
            return capability.graphQLGroups.map { group in
                OwnedGroup(owner: owner, group: group, endpoint: group.endpoint(nil))
            }
        }
        let ofTheHost = hostGroups.map { group in
            OwnedGroup(owner: Self.hostGroupOwner, group: group, endpoint: group.endpoint(nil))
        }
        return ofCapabilities + ofTheHost
    }

    /// The close of every capability, in capability order: what
    /// `MultiTool.Registry.close()` runs at the end of the session.
    ///
    /// The closes are read from ``registrations``, as the groups of the
    /// capabilities are: the registry keeps no capability. A rebuild keeps
    /// each capability, or takes the refreshed form of an `MCPCapability`,
    /// so each registry of one source closes the same capabilities.
    ///
    /// - Returns: the closes.
    func capabilityCloses() -> [@Sendable () async -> Void] {
        registrations.compactMap { registration in
            guard case .capability(let capability) = registration else { return nil }
            return { await capability.close() }
        }
    }

    /// Examines the groups, and keeps one group for each name.
    ///
    /// - Parameter groups: the groups of the capabilities, in capability
    ///   order, and then the groups of the host.
    /// - Returns: the groups, in the same order, with each group that an
    ///   earlier group of the same name and the same endpoint instance holds
    ///   removed.
    /// - Throws: `MultiToolBuilderError` of kind `.illegalGroupName` when the
    ///   name of a group is not a legal TypeScript identifier, of kind
    ///   `.illegalGroupVersion` when the version of a group holds a text that
    ///   `GraphQLCatalogGroup.isValidVersionPart(_:)` refuses, and of kind
    ///   `.duplicateGroup` when two groups of one name have two endpoint
    ///   instances.
    static func validatedGroups(_ groups: [OwnedGroup]) throws -> [GraphQLCatalogGroup] {
        for owned in groups {
            try validateNameAndVersion(of: owned)
        }
        return try groups.enumerated()
            .filter { index, owned in try isFirstOfItsName(owned, after: groups[..<index]) }
            .map(\.element.group)
    }

    /// Refuses a group whose name or version cannot be a part of the
    /// composed version of the one endpoint.
    ///
    /// A legal TypeScript identifier never holds the `:` or the `,` that
    /// `GraphQLCatalogGroup.isValidVersionPart(_:)` refuses, so the name
    /// check refuses each such name.
    ///
    /// - Parameter owned: the group.
    /// - Throws: `MultiToolBuilderError` of kind `.illegalGroupName` or
    ///   `.illegalGroupVersion`, naming the group.
    private static func validateNameAndVersion(of owned: OwnedGroup) throws {
        let name = owned.group.name
        try validateGroupName(name)
        let version = owned.endpoint.version
        guard GraphQLCatalogGroup.isValidVersionPart(version) else {
            throw MultiToolBuilderError(
                kind: .illegalGroupVersion,
                name: name,
                message: "The GraphQL catalog group \"\(name)\" of \(owned.owner) has the version "
                    + "\"\(version)\". A group version must not hold "
                    + "\"\(GraphQLCatalogGroup.versionNameSeparator)\" or "
                    + "\"\(GraphQLCatalogGroup.versionGroupSeparator)\", because the version of "
                    + "the one endpoint joins the groups as <name>:<version> with commas."
            )
        }
    }

    /// Tells if a group is the first group of its name.
    ///
    /// - Parameters:
    ///   - owned: the group.
    ///   - earlier: the groups before it, in capability order.
    /// - Returns: `true` when no earlier group has its name, and `false`
    ///   when the first earlier group of its name has the same endpoint
    ///   instance: one package instance gives one group two times.
    /// - Throws: `MultiToolBuilderError` of kind `.duplicateGroup`, naming
    ///   the group and both owners, when the first earlier group of its name
    ///   has another endpoint.
    private static func isFirstOfItsName(
        _ owned: OwnedGroup, after earlier: ArraySlice<OwnedGroup>
    ) throws -> Bool {
        let name = owned.group.name
        guard let first = earlier.first(where: { candidate in candidate.group.name == name }) else { return true }
        guard isSameInstance(first.endpoint, owned.endpoint) else {
            throw MultiToolBuilderError(
                kind: .duplicateGroup,
                name: name,
                message: "Two GraphQL catalog groups have the name \"\(name)\": the group of "
                    + "\(first.owner) and the group of \(owned.owner). Each group is one field "
                    + "of the root Query and of the root Mutation, so its name must be unique. "
                    + "Remove one of the two groups."
            )
        }
        return false
    }

    /// Tells if two endpoints are one instance of a class.
    ///
    /// An endpoint that is a value type has no identity, so two of them are
    /// never one instance.
    ///
    /// - Parameters:
    ///   - first: an endpoint.
    ///   - second: another endpoint.
    /// - Returns: `true` when the two are the same class instance.
    private static func isSameInstance(_ first: any GraphQLEndpoint, _ second: any GraphQLEndpoint) -> Bool {
        type(of: first) is AnyClass && (first as AnyObject) === (second as AnyObject)
    }

    /// The text that names a capability in an error message about a group.
    ///
    /// - Parameter capability: the capability.
    /// - Returns: "the tool `<noun>` of the host" for an operation tool that
    ///   the host mounted with `withOperationTool(noun:tool:)`, and "the
    ///   capability `<noun>`" for each other capability.
    private static func owner(of capability: any Capability) -> String {
        guard capability is OperationToolCapability else { return "the capability `\(capability.noun)`" }
        return "the tool `\(capability.noun)` of the host"
    }
}
