// `FilesGraph` as the group `files` of the unified GraphQL namespace (Extras
// `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5; step 3,
// card 01M9B5X64DK068DCEC7DGYHW6Q).
//
// The group is a catalog keyed by a path: the id of a file is its path. Each
// field of the group delegates to a root field of this endpoint: `list` to
// `files`, `show` to `file`, `search` to `search`, `add` to `addFile`,
// `update` to `updateFile`, `trash` to `trashFile` and `cursor` to `cursor`.
// The other reads and writes of the files are the fields of the noun that are
// not standard. The feed is `filesChanged`.

import FoundationModelsExtras

extension FilesGraph: SchemaOnlyGroupSource {
    /// The columns of the catalog noun `file` in the group: the content, the
    /// search and the Trash.
    static let catalogColumns: Set<GraphQLCatalogColumn> = [.content, .search, .trash]

    /// The reason of the standard fields of the Trash that the group does not
    /// have: the decision of the user (2026-12-08).
    private static let finderRestores =
        "trashFile moves a file to the macOS Trash, and Finder puts a file back (the decision of the user)."

    /// The standard fields of the noun that the group does not have, each with
    /// its reason, by the standard name.
    static let standardFieldExceptions: [String: String] = [
        GraphQLCatalogGroup.Standard.restore: finderRestores,
        GraphQLCatalogGroup.Standard.emptyTrash: finderRestores,
    ]

    /// The root query fields of the endpoint that are fields of the noun and
    /// not standard, each with the same name in the group.
    static let extraQueryFields = ["diffs", "diff", "glob", "grep"]

    /// The root mutation fields of the endpoint that are fields of the noun
    /// and not standard, each with the same name in the group.
    static let extraMutationFields = ["removeFile", "patchFiles", "addFolder", "removeFolder"]

    /// The name hints of the group and of this endpoint alone, from the noun
    /// table of a file (``GroupNameHints``). They read only static values.
    ///
    /// - Returns: The hints.
    static func describedNameHints() -> GroupNameHints {
        GroupNameHints(
            of: describedGroup(), operationVerbs: FileNames.toolOperationVerbs,
            fieldVerbs: FileNames.namedFieldVerbNames)
    }

    /// The name hints of the group and of each endpoint, from the static SDL and tables of the `files` tool
    /// (``GroupNameHints``). They are the same for each endpoint, and the process makes them one time: the build of
    /// the schema of the hints is never freed.
    static let endpointNameHints = describedNameHints()

    /// The group of this endpoint, with the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group())
    }

    /// The schema-only form of the group `files`: the same group as
    /// ``catalogGroup``, with an endpoint that refuses each call with
    /// `STORE_NOT_BOUND`. It opens no folder, starts no watch and reads no
    /// file. The host binds the endpoint of the folder of a session at the
    /// call with `with(endpoint:)`.
    ///
    /// - Returns: The group.
    /// - Throws: The error of the build of the schema.
    public static func schemaOnlyGroup() throws -> GraphQLCatalogGroup {
        try makeSchemaOnlyGroup()
    }

    /// The group of this endpoint. It gives this endpoint for each session: a
    /// host maps the `sessionFolder` group to the endpoint of the folder of a
    /// session with `with(endpoint:)`.
    ///
    /// - Returns: The group.
    func group() -> GraphQLCatalogGroup {
        Self.group(endpoint: { [self] _ in self })
    }

    /// The group `files` over an endpoint resolver.
    ///
    /// The standard fields come from the noun table and the columns, with no
    /// field of ``standardFieldExceptions``. The group is a catalog with
    /// changes.
    ///
    /// - Parameter endpoint: Gives the endpoint of the group for the id of a
    ///   session, or for `nil`.
    /// - Returns: The group.
    static func group(endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint) -> GraphQLCatalogGroup {
        let standard = GraphQLCatalogGroup.standardFields(
            of: FileNames.file, columns: catalogColumns,
            endpointFields: [FileNames.contractSearchField: FileNames.searchField])
        let sameName = { (names: [String]) in Dictionary(uniqueKeysWithValues: names.map { name in (name, name) }) }
        return GraphQLCatalogGroup(
            name: endpointName,
            owner: GraphQLCatalogGroup.multitoolOwner,
            noun: FileNames.file,
            scope: endpointScope,
            sdl: schemaText,
            standardFields: GraphQLCatalogGroup.Fields(
                query: standard.query,
                mutation: standard.mutation.filter { name, _ in standardFieldExceptions[name] == nil }),
            extraFields: GraphQLCatalogGroup.Fields(
                query: sameName(extraQueryFields), mutation: sameName(extraMutationFields)),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            endpoint: endpoint)
    }
}
