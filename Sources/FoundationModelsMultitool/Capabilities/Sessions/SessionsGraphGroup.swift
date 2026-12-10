// `SessionsGraph` as the group `sessions` of the unified GraphQL namespace
// (Extras `docs/SHARED-SURFACES.md`, "The unified namespace", parts 3 to 5;
// card 01M9B5X1D5DZMNG7END1EZ7EQN).
//
// Each field of the group delegates to a root field of this endpoint, thus the
// endpoint, its resolvers and its goldens do not change. The standard fields
// come from the noun table of a session and its columns. Each other root field
// of the endpoint is a declared field of the group: a field on a session has
// its verb as its name (`sessions { fork }`), and each other field keeps its
// name (`sessions { sendMessage }`, `sessions { inbox }`). The old name
// `startSession` of `addSession` is not a field: one operation has one name,
// and an old name gets no alias. The feeds are `sessionsChanged` and the two
// feeds of the external sessions.

import FoundationModelsExtras

extension SessionsGraph {
    /// The columns of the catalog noun `session` in the group: the search
    /// and the Trash.
    static let catalogColumns: Set<GraphQLCatalogColumn> = [.search, .trash]

    /// The root fields of `Subscription` of the endpoint that are not the
    /// standard feed `changes`. Each one is the feed `sessions<Feed>`.
    static let extraFeeds = ["externalSessionChanges", "externalSessionUpdates"]

    /// The root query fields of the endpoint that are not standard. A field
    /// with a verb and a noun declares the operation of the tool that does
    /// its work. Each other field is not a verb and a noun, and keeps its
    /// name: `inbox`, `message` and `messages` read messages and mark none read.
    static let extraQueryFields: [GraphQLCatalogGroup.ExtraField] = [
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "share", verb: ShowShare.verb, noun: ShowShare.noun),
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "inbox"),
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "message"),
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "messages"),
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "pinnedSessions"),
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "recentSessions"),
        GraphQLCatalogGroup.ExtraField(root: .query, packageField: "unreadableFolders"),
        GraphQLCatalogGroup.ExtraField(
            root: .query, packageField: "externalSessions", verb: ListExternalSessions.verb,
            noun: ListExternalSessions.noun),
        GraphQLCatalogGroup.ExtraField(
            root: .query, packageField: "externalSessionCounts", verb: CountExternalSessions.verb,
            noun: CountExternalSessions.noun),
    ]

    /// The declared fields of the group that are not standard: the queries
    /// of ``extraQueryFields``, and each mutation of
    /// ``SessionsGraphMutation/all`` that is not a standard field of the
    /// columns, with the verb and the noun of its work. Thus `tagSession` is
    /// `tag` and `forkSession` is `fork`. A mutation on another noun keeps
    /// its name: for example `sendMessage`, and `updateShare`, which declares
    /// the verb `edit` of its work. A mutation that keeps an old verb in its
    /// name (``SessionsGraphMutation/oldVerb``), that is `startSession`, is
    /// not a field: `add` is the one name of its operation.
    static let declaredExtraFields: [GraphQLCatalogGroup.ExtraField] = {
        let standard = Set(
            GraphQLCatalogGroup.standardFields(of: SessionNames.session, columns: catalogColumns).mutation.values)
        let mutations = SessionsGraphMutation.all.filter { mutation in
            !standard.contains(mutation.name) && mutation.oldVerb == nil
        }.map { mutation in
            GraphQLCatalogGroup.ExtraField(
                root: .mutation, packageField: mutation.name, verb: mutation.verb, noun: mutation.noun)
        }
        return extraQueryFields + mutations
    }()

    /// The group of this endpoint, with the marks of the endpoint
    /// (``fieldMarks``) and the name hints of ``groupNameHints``.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: group(marks: fieldMarks))
    }

    /// The name hints of the group and of this endpoint alone
    /// (``endpointNameHints``).
    var groupNameHints: GroupNameHints {
        Self.endpointNameHints
    }

    /// The name hints of this endpoint alone (``GroupNameHints/package``): a door in front of the endpoint gives them
    /// in its correction of a wrong name.
    public var nameHints: [String: String] {
        groupNameHints.package
    }

    /// The schema of the endpoint that the gate at its door checks each document against (``endpointGateSchema``).
    var gateSchema: GraphQLGateSchema {
        Self.endpointGateSchema
    }

    /// The schema of each endpoint, built one time (`GraphQLGateSchema(endpoint:)`), so the gate builds no schema
    /// for a call. The SDL of the endpoint is static, the same for each directory, so the process builds it one time,
    /// over an empty directory in memory, as ``endpointNameHints``.
    static let endpointGateSchema = GraphQLGateSchema(endpoint: endpoint(of: InMemorySessionDirectory()))

    /// The name hints of the group and of each endpoint, from the noun
    /// tables of the `sessions` tool (``GroupNameHints``). They read only the
    /// static SDL, marks and tables, so they are the same for each directory,
    /// and the process makes them one time, over an empty directory in
    /// memory, as ``endpointFieldMarks``.
    static let endpointNameHints = GroupNameHints(
        of: endpoint(of: InMemorySessionDirectory()).group(marks: endpointFieldMarks), tables: SessionNames.tables)

    /// The group of this endpoint, of the form `catalog`, with some marks.
    ///
    /// The standard fields come from the noun table ``SessionNames/session``
    /// and ``catalogColumns``: `list`, `show`, `search`, `cursor`, `add`,
    /// `update`, `trash`, `restore` and `emptyTrash`. A session keeps its id
    /// in the Trash. The other fields are ``declaredExtraFields``. The SDL of
    /// the group is the SDL of the endpoint, which is the same for each
    /// directory. The group gives this endpoint for each session, because the
    /// host has one directory of sessions.
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: Self.endpointName,
            owner: GraphQLCatalogGroup.multitoolOwner,
            noun: SessionNames.session,
            scope: scope,
            sdl: schema,
            standardFields: GraphQLCatalogGroup.standardFields(of: SessionNames.session, columns: Self.catalogColumns),
            declaredExtraFields: Self.declaredExtraFields,
            feeds: GraphQLCatalogGroup.feeds(ofGroup: Self.endpointName, extraFeeds: Self.extraFeeds),
            fieldMarks: marks,
            endpoint: { [self] _ in self })
    }
}
