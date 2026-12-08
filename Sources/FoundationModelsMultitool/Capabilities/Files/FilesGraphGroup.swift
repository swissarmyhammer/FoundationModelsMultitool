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

extension FilesGraph {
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

    /// The group of this endpoint.
    ///
    /// The standard fields come from the noun table and the columns, with no
    /// field of ``standardFieldExceptions``. The group is a catalog with
    /// changes. It gives this endpoint for each session: a host maps the
    /// `sessionFolder` group to the endpoint of the folder of a session with
    /// `with(endpoint:)`.
    public var catalogGroup: GraphQLCatalogGroup {
        let standard = GraphQLCatalogGroup.standardFields(
            of: FileNames.file, columns: Self.catalogColumns,
            endpointFields: [FileNames.contractSearchField: FileNames.searchField])
        let sameName = { (names: [String]) in Dictionary(uniqueKeysWithValues: names.map { name in (name, name) }) }
        return GraphQLCatalogGroup(
            name: Self.endpointName,
            owner: GraphQLCatalogGroup.multitoolOwner,
            noun: FileNames.file,
            scope: scope,
            sdl: schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: standard.query,
                mutation: standard.mutation.filter { name, _ in Self.standardFieldExceptions[name] == nil }),
            extraFields: GraphQLCatalogGroup.Fields(
                query: sameName(Self.extraQueryFields), mutation: sameName(Self.extraMutationFields)),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName),
            fieldMarks: .none,
            endpoint: { [self] _ in self })
    }
}
