// `SessionsGroupTests` — the group `sessions` of the unified GraphQL
// namespace (Extras `docs/SHARED-SURFACES.md`, "The unified namespace",
// parts 3 to 5; card 01M9B5X1D5DZMNG7END1EZ7EQN): its fields, its feeds, its
// endpoint and its marks. `SessionsConformanceTests` runs the group check, and
// `SessionsGroupCompositionTests` runs the group in the composed endpoint.
//
// Each case uses its own `InMemorySessionDirectory`. No case reads a clock or
// waits for a time.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

@Suite("SessionsGroupTests")
struct SessionsGroupTests {
    /// The standard fields of the group, with the root field of the endpoint
    /// of each one.
    private static let standardFields = GraphQLCatalogGroup.Fields(
        query: ["list": "sessions", "show": "session", "search": "searchSessions", "cursor": "cursor"],
        mutation: [
            "add": "addSession", "update": "updateSession", "trash": "trashSession", "restore": "restoreSession",
            "emptyTrash": "emptyTrash",
        ])

    /// The fields of the group that are not standard, with the root field of
    /// the endpoint of each one. A field on the noun of the group has its
    /// verb as its name, and each other field keeps its name. The old name
    /// `startSession` of `addSession` is not a field.
    private static let extraFields = GraphQLCatalogGroup.Fields(
        query: [
            "share": "share", "inbox": "inbox", "message": "message",
            "messages": "messages",
            "pinnedSessions": "pinnedSessions", "recentSessions": "recentSessions",
            "unreadableFolders": "unreadableFolders", "externalSessions": "externalSessions",
            "externalSessionCounts": "externalSessionCounts",
        ],
        mutation: [
            "tag": "tagSession", "untag": "untagSession", "fork": "forkSession",
            "sendMessage": "sendMessage", "replyMessage": "replyMessage", "updateMessage": "updateMessage",
            "addShare": "addShare", "updateShare": "updateShare", "removeShare": "removeShare",
            "continueExternalSession": "continueExternalSession",
            "rebuildExternalSessionIndex": "rebuildExternalSessionIndex",
        ])

    /// The feeds of the group, with the root field of `Subscription` of the
    /// endpoint of each one.
    private static let feeds = [
        "sessionsChanged": "changes", "sessionsExternalSessionChanges": "externalSessionChanges",
        "sessionsExternalSessionUpdates": "externalSessionUpdates",
    ]

    /// A directory with no session, its tool, its endpoint and the group of
    /// the tool.
    private struct Setup {
        /// The directory.
        let directory = InMemorySessionDirectory()

        /// The tool over ``directory``.
        let tool: SessionsTool

        /// The endpoint of ``directory``.
        let endpoint: SessionsGraph

        /// The group of ``tool``.
        let group: GraphQLCatalogGroup

        /// Makes the tool, the endpoint and the group.
        ///
        /// - Throws: An error when the tool gives no group.
        init() throws {
            tool = try SessionsTool(directory: directory)
            endpoint = SessionsGraph.endpoint(of: directory)
            group = try #require(tool.graphQLGroups.first)
        }
    }

    /// The names of the root fields of one root type of an SDL.
    ///
    /// - Parameters:
    ///   - sdl: The SDL.
    ///   - root: The root type.
    /// - Returns: The names, or none when the SDL has no such root type.
    /// - Throws: An error when the SDL does not build.
    private static func rootFields(of sdl: String, _ root: KeyPath<GraphQLSchema, GraphQLObjectType?>) throws
        -> Set<String>
    {
        Set(try buildSchema(source: sdl)[keyPath: root].map { type in try type.fields().keys } ?? [])
    }

    /// The coordinate of each root field that a field or a feed of a group
    /// delegates to, for example `Mutation.forkSession`.
    ///
    /// - Parameter group: The group.
    /// - Returns: The coordinates.
    private static func delegatedCoordinates(of group: GraphQLCatalogGroup) -> Set<String> {
        let queries = Array(group.standardFields.query.values) + group.extraFields.query.values
        let mutations = Array(group.standardFields.mutation.values) + group.extraFields.mutation.values
        return Set(
            queries.map { "Query.\($0)" } + mutations.map { "Mutation.\($0)" }
                + group.feeds.values.map { "Subscription.\($0)" })
    }

    @Test("the tool gives one group")
    func theToolGivesOneGroup() throws {
        #expect(try Setup().tool.graphQLGroups.count == 1)
    }

    @Test("the group is sessions, of the form catalog, with the server scope")
    func theGroupIsACatalog() throws {
        let group = try Setup().group

        #expect(group.name == SessionsGraph.endpointName)
        #expect(group.form == .catalog)
        #expect(group.scope == .server)
    }

    @Test("the owner of the group is this package")
    func theOwnerIsThisPackage() throws {
        #expect(try Setup().group.owner == "FoundationModelsMultitool")
    }

    @Test("the noun of the group is the noun table of a session, with a Trash that keeps the id")
    func theNounKeepsTheIdInTheTrash() throws {
        #expect(try Setup().group.noun?.trashIdentity == .itemID)
    }

    @Test("the standard fields of the group delegate to the root fields of the endpoint")
    func theStandardFields() throws {
        #expect(try Setup().group.standardFields == Self.standardFields)
    }

    @Test("each other root field of the endpoint is a field of the group, a field on a session with its verb")
    func theExtraFields() throws {
        #expect(try Setup().group.extraFields == Self.extraFields)
    }

    @Test("the group has the feed sessionsChanged and the two feeds of the external sessions")
    func theFeeds() throws {
        #expect(try Setup().group.feeds == Self.feeds)
    }

    @Test("each root field of the endpoint is a field or a feed of the group, except the old name startSession")
    func eachRootFieldIsInTheGroup() throws {
        let group = try Setup().group
        let roots: [(String, KeyPath<GraphQLSchema, GraphQLObjectType?>)] = [
            ("Query", \.queryType), ("Mutation", \.mutationType), ("Subscription", \.subscriptionType),
        ]
        let endpointCoordinates = try roots.flatMap { name, root in
            try Self.rootFields(of: group.sdl, root).map { field in "\(name).\(field)" }
        }

        let oldName = "Mutation.\(SessionsGraphMutation.start.name)"

        #expect(Set(endpointCoordinates).subtracting([oldName]) == Self.delegatedCoordinates(of: group))
    }

    @Test("the SDL of the group is the SDL of the endpoint")
    func theSDL() throws {
        let setup = try Setup()

        #expect(setup.group.sdl == setup.endpoint.schema)
    }

    @Test("the group gives the endpoint of the tool, with a session and with no session")
    func theEndpoint() throws {
        let setup = try Setup()

        #expect(
            [nil, "session-1"].allSatisfy { session in
                setup.group.endpoint(session) as? SessionsGraph === setup.endpoint
            })
    }

    @Test("the group gives the marks of its endpoint")
    func theGroupGivesTheMarksOfTheEndpoint() throws {
        let setup = try Setup()

        #expect(setup.group.fieldMarks == setup.endpoint.fieldMarks)
    }

    @Test("each field and each feed of the group has a mark")
    func noFieldIsUnmarked() throws {
        let group = try Setup().group

        #expect(Self.delegatedCoordinates(of: group).filter { group.fieldMarks[$0] == nil } == [])
    }

    @Test("the marks of the group keep the content marks: the messages of a session run read session and read message")
    func theMarksKeepTheContentMarks() throws {
        let mark = try Setup().group.fieldMarks["Session.messages"]

        #expect(mark?.operations.map(\.op) == [ReadSession.opString, ReadMessage.opString])
    }

    @Test("the snippet of a row of the unified search, which is transcript text, runs read session and read message")
    func theSnippetOfARowRunsReadSession() throws {
        let mark = try Setup().group.fieldMarks["SearchRow.snippet"]

        #expect(mark?.operations.map(\.op) == [ReadSession.opString, ReadMessage.opString])
    }

    @Test("a declared field that the table does not mark gets the derived mark of its operation")
    func aFieldWithNoTableMarkGetsTheDerivedMark() throws {
        let setup = try Setup()
        var group = setup.endpoint.group(marks: .none)
        group.declaredExtraFields.append(
            GraphQLCatalogGroup.ExtraField(
                root: .mutation, packageField: Self.unmarkedField, verb: ExportSession.verb, noun: ExportSession.noun))
        group.extraFields.mutation[ExportSession.verb] = Self.unmarkedField

        let marks = SessionsGraph.marks(of: group, tool: setup.tool)

        #expect(marks["Mutation.\(Self.unmarkedField)"]?.operations.map(\.op) == [ExportSession.opString])
    }

    /// A root mutation that the endpoint does not have, so the table of the
    /// marks does not mark it.
    private static let unmarkedField = "exportSession"

    @Test("the marks of the group keep the renamed parameters of the table: externalSessions reads first as limit")
    func theMarksKeepTheRenamedParameters() throws {
        let mark = try Setup().group.fieldMarks["Query.externalSessions"]

        #expect(mark?.operations.first?.renamedParameters["limit"] == "first")
    }
}
