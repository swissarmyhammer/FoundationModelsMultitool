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

    /// The operations of the fields of the group whose set is not the set of
    /// the catalog contract, by the name of the field in the group: the
    /// operation of the `files` tool that does the work of the field
    /// (``FileNames/toolOperationVerbs``). `show` is not here: it runs `list
    /// files` (``otherReadOperations``), and the content of a file is the
    /// nested field `File.text`. `addFolder` runs `write file`: no operation of the tool
    /// makes a folder alone, but `write file` makes each folder of its path,
    /// so a folder is a part of the work of `write file`. `removeFile` and
    /// `removeFolder` delete for good, with no Trash: they run `trash file`
    /// and `edit file`, whose patch deletes a file, so a rule about a delete
    /// sees them.
    static let markOperations: [String: [String]] = [
        GraphQLCatalogGroup.Standard.add: [WriteFile.opString],
        "addFolder": [WriteFile.opString],
        "glob": [SearchFiles.opString],
        "grep": [SearchFiles.opString],
        "patchFiles": [EditFile.opString],
        "removeFile": [TrashFile.opString, EditFile.opString],
        "removeFolder": [TrashFile.opString, EditFile.opString],
    ]

    /// The fields of the endpoint that give the content of a file, each as
    /// `Type.field`. Each one runs `read file` (``FileContentMarks``). The
    /// `snippet` of a row of the unified search is the line of a hit.
    static let contentFields = [
        "File.text", "FileDiff.diff", "GrepLine.text", "FileSearchHit.text", "SearchRow.snippet",
    ]

    /// The fields that give the facts of files and are not the field of an
    /// operation, each with the operation that they read under, by the
    /// coordinate of the field: the item, the diffs and the feed give the
    /// paths and the facts that `list files` gives. The content is the nested
    /// field `File.text` and `FileDiff.diff`.
    static let otherReadOperations: [String: [String]] = [
        "Query.file": [ListFiles.opString],
        "Query.diffs": [ListFiles.opString],
        "Query.diff": [ListFiles.opString],
        "Subscription.changes": [ListFiles.opString],
    ]

    /// The root fields of the endpoint that give no data, each as
    /// `Type.field`: the cursor. Each one gets a mark with no operation.
    static let readFields = ["Query.cursor"]

    /// The marks of the endpoint and of its group: the marks that the group
    /// derives from the operations of the `files` tool
    /// (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)`),
    /// the marks of ``otherReadOperations`` and of ``readFields``, and the
    /// mark `read file` of each field of ``contentFields``.
    ///
    /// - Parameter group: The group of the endpoint with no marks.
    /// - Returns: The marks.
    static func marks(of group: GraphQLCatalogGroup) -> GraphQLFieldMarks {
        let tool = FileContentMarks.describingTool()
        let derived = GraphQLToolFieldMarks.derivedMarks(of: group, tool: tool, operations: markOperations)
        let roots = GraphQLToolFieldMarks.addingReads(
            otherReadOperations, tool: tool,
            to: derived.merging(GraphQLToolFieldMarks.readMarks(of: readFields)) { group, _ in group })
        return GraphQLFieldMarks(
            roots.merging(FileContentMarks.marks(of: contentFields, tool: tool)) { root, _ in root })
    }

    /// The marks of the group (``marks(of:)``). They read only static values.
    ///
    /// - Returns: The marks.
    static func describedMarks() -> GraphQLFieldMarks {
        marks(of: describedGroup(marks: .none))
    }

    /// The name hints of the group and of this endpoint alone, from the noun
    /// table of a file (``GroupNameHints``). They read only static values.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The hints.
    static func describedNameHints(marks: GraphQLFieldMarks) -> GroupNameHints {
        GroupNameHints(
            of: describedGroup(marks: marks), operationVerbs: FileNames.toolOperationVerbs,
            fieldVerbs: FileNames.namedFieldVerbNames)
    }

    /// The group of this endpoint, with the marks of the endpoint
    /// (``fieldMarks``) and the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group(marks: fieldMarks))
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

    /// The group of this endpoint, with some marks. It gives this endpoint for
    /// each session: a host maps the `sessionFolder` group to the endpoint of
    /// the folder of a session with `with(endpoint:)`.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        Self.group(marks: marks, endpoint: { [self] _ in self })
    }

    /// The group `files`, with some marks, over an endpoint resolver.
    ///
    /// The standard fields come from the noun table and the columns, with no
    /// field of ``standardFieldExceptions``. The group is a catalog with
    /// changes.
    ///
    /// - Parameters:
    ///   - marks: The marks of the group.
    ///   - endpoint: Gives the endpoint of the group for the id of a session,
    ///     or for `nil`.
    /// - Returns: The group.
    static func group(
        marks: GraphQLFieldMarks, endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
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
            fieldMarks: marks,
            endpoint: endpoint)
    }
}
