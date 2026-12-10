import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the unified search: the root field `search(query:first:nouns:after:)` of the composed schema, which
/// fans out to the standard `search` of each group, and gives one section for each noun, in the order of the group
/// names.
@Suite("ComposedUnifiedSearchTests")
struct ComposedUnifiedSearchTests {
    /// The decoded response of a run.
    typealias Response = ComposedGraphQLPrePassTests.Response

    /// The session of the calls that have one.
    static let session = "s1"

    /// The probe of the case.
    let probe = CompositionProbe()

    /// The selection of each case: each field of the result, of a section, of a row and of a section error.
    static let selection =
        "{ sections { noun rows { id noun title snippet matchedKeys } nextCursor total error { code message } } "
        + "unknownKeys }"

    // MARK: - Helpers

    /// Gives the `apples` group with two items and the `zebras` group with one item.
    ///
    /// - Parameters:
    ///   - applesScope: The scope of the `apples` group. The default is ``GraphQLEndpointScope/server``.
    ///   - applesMarks: The marks of the `apples` package. The default has none.
    /// - Returns: The groups, the `zebras` group first, so that a case sees the order of the names.
    /// - Throws: An error of the schema builder of a package.
    func applesAndZebras(
        applesScope: GraphQLEndpointScope = .server, applesMarks: GraphQLFieldMarks = .none
    ) throws -> [GraphQLCatalogGroup] {
        [
            try UnifiedSearchGroups.group("zebras", noun: "zebra", titles: ["Zed"], probe: probe),
            try UnifiedSearchGroups.group(
                "apples", noun: "apple", titles: ["Fuji", "Gala"], probe: probe, scope: applesScope,
                fieldMarks: applesMarks),
        ]
    }

    /// Runs a document on the composed schema of some groups, and gives the decoded response.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document. The default has none.
    ///   - groups: The groups of the schema.
    ///   - viewer: The viewer of the call. The default is a person.
    ///   - session: The session of the call. The default is ``session``.
    ///   - gate: The gate of the call. The default is a root run with no host rule.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    func run(
        _ query: String, variables: [String: Map] = [:], on groups: [GraphQLCatalogGroup],
        viewer: GraphQLViewer? = ComposedGraphQLPrePassTests.person, session: String? = session,
        gate: ComposedGraphQLGate = .rootRunWithNoHostRule
    ) async throws -> Response {
        let json = try await asRootModel(viewer: viewer) {
            try await ComposedGraphQLSchema(groups: groups).execute(
                query: query, variables: variables, viewer: viewer, session: session, gate: gate,
                formattedWith: .sortedKeys)
        }
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Gives the search document with some arguments and the selection of each case.
    ///
    /// - Parameter arguments: The arguments of the root field, for example `query: "fuji"`.
    /// - Returns: The document.
    static func search(_ arguments: String) -> String {
        "{ search(\(arguments)) \(selection) }"
    }

    /// Gives the sections of a response.
    ///
    /// - Parameter response: The response.
    /// - Returns: The sections, or none when the response has no result.
    static func sections(of response: Response) -> [Map] {
        response.data?["search"]["sections"].array ?? []
    }

    /// Gives the noun of each section of a response, in the order of the sections.
    ///
    /// - Parameter response: The response.
    /// - Returns: The nouns.
    static func nouns(of response: Response) -> [String] {
        sections(of: response).map { section in section["noun"].string ?? "" }
    }

    /// Gives a short form of each section of a response: the noun, the code of the error or `-`, and the titles of
    /// the rows, for example `apple:-:Fuji,Gala`.
    ///
    /// - Parameter response: The response.
    /// - Returns: The short forms, in the order of the sections.
    static func shortForms(of response: Response) -> [String] {
        sections(of: response).map { section in
            let titles = (section["rows"].array ?? []).map { row in row["title"].string ?? "" }
            return [section["noun"].string ?? "", section["error"]["code"].string ?? "-", titles.joined(separator: ",")]
                .joined(separator: ":")
        }
    }

    // MARK: - The order

    @Test("the sections come in the order of the names of the groups")
    func sectionsComeInGroupNameOrder() async throws {
        let response = try await run(Self.search("query: \"fruit\""), on: try applesAndZebras())

        #expect(Self.nouns(of: response) == ["apple", "zebra"], "response: \(response)")
    }

    @Test("the order of the nouns argument does not change the order of the sections")
    func nounsArgumentDoesNotOrderTheSections() async throws {
        let response = try await run(
            Self.search("query: \"fruit\", nouns: [\"zebra\", \"apple\"]"), on: try applesAndZebras())

        #expect(Self.nouns(of: response) == ["apple", "zebra"], "response: \(response)")
    }

    @Test("a section has the rows of the search of its group, in the order of that search")
    func sectionHasTheRowsOfItsGroup() async throws {
        let response = try await run(Self.search("query: \"fruit\""), on: try applesAndZebras())

        #expect(Self.shortForms(of: response) == ["apple:-:Fuji,Gala", "zebra:-:Zed"], "response: \(response)")
    }

    @Test("the aliases of the fields of the result keep their response keys")
    func aliasesKeepTheirResponseKeys() async throws {
        let response = try await run(
            "{ found: search(query: \"fruit\") { parts: sections { kind: noun } } }", on: try applesAndZebras())

        #expect(
            response.data?["found"]["parts"].array?.map { part in part["kind"].string ?? "" } == ["apple", "zebra"],
            "response: \(response)")
    }

    // MARK: - The gate

    @Test("a group that the gate denies gives its section with the coded error and no rows")
    func deniedGroupGivesItsSectionWithTheError() async throws {
        let check = ComposedGraphQLPrePassTests.RecordingCheck(denial: ComposedGraphQLPrePassTests.denial)

        let response = try await run(
            Self.search("query: \"fruit\""), on: try applesAndZebras(applesMarks: UnifiedSearchGroups.applesMarks),
            gate: .rootRun(checks: [check]))

        #expect(
            Self.shortForms(of: response) == ["apple:\(ComposedGraphQLPrePassTests.ruleDeniedCode):", "zebra:-:Zed"],
            "response: \(response)")
    }

    @Test("a group that the gate denies does not fail the call")
    func deniedGroupDoesNotFailTheCall() async throws {
        let check = ComposedGraphQLPrePassTests.RecordingCheck(denial: ComposedGraphQLPrePassTests.denial)

        let response = try await run(
            Self.search("query: \"fruit\""), on: try applesAndZebras(applesMarks: UnifiedSearchGroups.applesMarks),
            gate: .rootRun(checks: [check]))

        #expect(response.errors == nil, "response: \(response)")
    }

    @Test("the error of the search of one group goes in its section, and the other sections stay")
    func packageErrorGoesInItsSection() async throws {
        let groups = [
            try UnifiedSearchGroups.group("apples", noun: "apple", titles: ["Fuji"], probe: probe, fails: true),
            try UnifiedSearchGroups.group("zebras", noun: "zebra", titles: ["Zed"], probe: probe),
        ]

        let response = try await run(Self.search("query: \"fruit\""), on: groups)

        #expect(
            Self.shortForms(of: response) == ["apple:\(UnifiedSearchThingFailure.failureCode):", "zebra:-:Zed"],
            "response: \(response)")
    }

    // MARK: - The nouns

    @Test("with nouns null, a group that the session does not have gives no section")
    func missingGroupGivesNoSectionWithNoNouns() async throws {
        let response = try await run(
            Self.search("query: \"fruit\""), on: try applesAndZebras(), gate: .rootRun(sessionGroups: ["zebras"]))

        #expect(Self.nouns(of: response) == ["zebra"], "response: \(response)")
    }

    @Test("with nouns null, a session folder group of a call with no session gives no section")
    func folderGroupWithNoSessionGivesNoSection() async throws {
        let response = try await run(
            Self.search("query: \"fruit\""), on: try applesAndZebras(applesScope: .sessionFolder), session: nil)

        #expect(Self.nouns(of: response) == ["zebra"], "response: \(response)")
    }

    @Test("a noun that the caller names and the session does not have gives a section with UNKNOWN_GROUP")
    func namedMissingGroupGivesASectionWithTheError() async throws {
        let response = try await run(
            Self.search("query: \"fruit\", nouns: [\"apple\"]"), on: try applesAndZebras(),
            gate: .rootRun(sessionGroups: ["zebras"]))

        #expect(
            Self.shortForms(of: response) == ["apple:\(ComposedGraphQLRefusal.unknownGroupCode):"],
            "response: \(response)")
    }

    @Test("a noun that the caller names and that no group has gives a section with UNKNOWN_NOUN")
    func namedUnknownNounGivesASectionWithTheError() async throws {
        let response = try await run(Self.search("query: \"fruit\", nouns: [\"pear\"]"), on: try applesAndZebras())

        #expect(
            Self.shortForms(of: response) == ["pear:\(ComposedUnifiedSearch.unknownNounCode):"],
            "response: \(response)")
    }

    @Test("nouns gives only the sections of the nouns that it names")
    func nounsGivesOnlyItsSections() async throws {
        let response = try await run(Self.search("query: \"fruit\", nouns: [\"zebra\"]"), on: try applesAndZebras())

        #expect(Self.nouns(of: response) == ["zebra"], "response: \(response)")
    }

    @Test("a noun with no row and no error has no section")
    func emptySectionIsLeftOut() async throws {
        let groups = [
            try UnifiedSearchGroups.group("apples", noun: "apple", titles: [], probe: probe),
            try UnifiedSearchGroups.group("zebras", noun: "zebra", titles: ["Zed"], probe: probe),
        ]

        let response = try await run(Self.search("query: \"fruit\""), on: groups)

        #expect(Self.nouns(of: response) == ["zebra"], "response: \(response)")
    }

    // MARK: - The pages

    @Test("first is the most rows of each section")
    func firstLimitsEachSection() async throws {
        let response = try await run(Self.search("query: \"fruit\", first: 1"), on: try applesAndZebras())

        #expect(Self.shortForms(of: response) == ["apple:-:Fuji", "zebra:-:Zed"], "response: \(response)")
    }

    @Test("a section gives the cursor of the next rows of its noun")
    func sectionGivesItsNextCursor() async throws {
        let response = try await run(Self.search("query: \"fruit\", first: 1"), on: try applesAndZebras())

        #expect(Self.sections(of: response).first?["nextCursor"].string == "1", "response: \(response)")
    }

    @Test("the nextCursor of a section as after, with its one noun, gives the next rows of that noun")
    func moreGivesTheNextRowsOfOneNoun() async throws {
        let groups = try applesAndZebras()
        let first = try await run(Self.search("query: \"fruit\", first: 1"), on: groups)
        let cursor = try #require(Self.sections(of: first).first?["nextCursor"].string)

        let more = try await run(
            "query($after: String) { search(query: \"fruit\", first: 1, nouns: [\"apple\"], after: $after) "
                + "\(Self.selection) }",
            variables: ["after": .string(cursor)], on: groups)

        #expect(Self.shortForms(of: more) == ["apple:-:Gala"], "response: \(more)")
    }

    @Test("after with no noun gives INVALID_CURSOR one time", arguments: ["", ", nouns: [\"apple\", \"zebra\"]"])
    func afterNeedsExactlyOneNoun(nouns: String) async throws {
        let response = try await run(Self.search("query: \"fruit\", after: \"1\"\(nouns)"), on: try applesAndZebras())

        #expect(
            response.errors?.count == 1 && response.firstCode == PageError.invalidCursor.code,
            "response: \(response)")
    }

    @Test("first below 1 gives INVALID_PAGE_SIZE one time")
    func firstBelowOneIsRefusedOneTime() async throws {
        let response = try await run(Self.search("query: \"fruit\", first: 0"), on: try applesAndZebras())

        #expect(
            response.errors?.count == 1 && response.firstCode == PageError.pageSizeBelowOne.code,
            "response: \(response)")
    }

    // MARK: - The counts and the keys

    @Test("a section gives the total of the search of its group")
    func sectionGivesTheTotalOfItsGroup() async throws {
        let response = try await run(Self.search("query: \"fruit\", first: 1"), on: try applesAndZebras())

        #expect(Self.sections(of: response).map { section in section["total"].int ?? -1 } == [2, 1])
    }

    @Test("unknownKeys holds the keys that no section knows")
    func unknownKeysAreTheKeysThatNoSectionKnows() async throws {
        let groups = [
            try UnifiedSearchGroups.group(
                "apples", noun: "apple", titles: ["Fuji"], probe: probe, unknownKeys: ["color", "size"]),
            try UnifiedSearchGroups.group("zebras", noun: "zebra", titles: [], probe: probe, unknownKeys: ["size"]),
        ]

        let response = try await run(Self.search("query: \"fruit\""), on: groups)

        #expect(response.data?["search"]["unknownKeys"].array?.compactMap(\.string) == ["size"])
    }

    // MARK: - The query

    @Test("a query that does not parse gives INVALID_QUERY one time")
    func badQueryIsRefusedOneTime() async throws {
        let response = try await run(Self.search("query: \") fuji\""), on: try applesAndZebras())

        #expect(response.errors?.count == 1 && response.firstCode == SearchQueryError.code, "response: \(response)")
    }

    @Test("a query that does not parse runs no group")
    func badQueryRunsNoGroup() async throws {
        _ = try await run(Self.search("query: \") fuji\""), on: try applesAndZebras())

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a query that asks for the Trash is refused one time, with the corrective of each plural")
    func trashQueryIsRefusedOneTime() async throws {
        let response = try await run(Self.search("query: \"is:trashed\""), on: try applesAndZebras())

        #expect(
            response.firstCorrection
                == [Trash.searchCorrective(nouns: "apples"), Trash.searchCorrective(nouns: "zebras")]
                .joined(separator: " "),
            "response: \(response)")
    }

    // MARK: - The secret value door

    @Test("a model's search call that gives a secret value gets SECRET_VALUE_REFUSED")
    func secretValueIsRefused() async throws {
        let response = try await run(
            Self.search("query: \"fruit\""), variables: Self.secretVariables, on: try applesAndZebras(), viewer: nil)

        #expect(response.firstCode == MCPServersRefusal.secretValueRefused.code, "response: \(response)")
    }

    @Test("a model's search call that gives a secret value runs no group")
    func secretValueRunsNoGroup() async throws {
        _ = try await run(
            Self.search("query: \"fruit\""), variables: Self.secretVariables, on: try applesAndZebras(), viewer: nil)

        #expect(probe.current.runs.isEmpty)
    }

    /// The variables of a call that give a field of a secret value.
    static let secretVariables: [String: Map] = [
        "input": .dictionary(
            .init(
                uniqueKeysWithValues: ModelSecretValueCheck.fieldNames.sorted().map { field in
                    (field, Map.dictionary(["KEY": .string("s3cr3t")]))
                }))
    ]

    // MARK: - The composition

    @Test("the composer refuses a group named search, the name of a root field of sah")
    func groupNamedSearchIsRefused() throws {
        let group = try UnifiedSearchGroups.group("search", noun: "search", titles: [], probe: probe)

        #expect(throws: GraphQLCompositionError.reservedRootFieldName(group: "search")) {
            try ComposedGraphQLSchema(groups: [group])
        }
    }

    @Test("the composed Query has the root field search")
    func composedQueryHasTheSearchField() throws {
        let composed = try ComposedGraphQLSchema(groups: try applesAndZebras())

        #expect(try composed.schema.queryType?.fields()[ComposedUnifiedSearch.fieldName] != nil)
    }

    @Test("the search groups of a composition of the schema-only groups of this package are files and mcpServers")
    func schemaOnlyGroupsComposeTheSearch() throws {
        let groups = [
            try FilesGraph.schemaOnlyGroup(), try MCPServersGraph.schemaOnlyGroup(),
            try SessionsGraph.schemaOnlyGroup(), try SnapshotsGraph.schemaOnlyGroup(),
        ]

        let composed = try ComposedGraphQLSchema(groups: groups)

        #expect(composed.unifiedSearch.groups.map(\.name) == [FilesGraph.endpointName, MCPServersGraph.endpointName])
    }

    @Test("the root field search runs with no group")
    func searchRunsWithNoGroup() async throws {
        let response = try await run(Self.search("query: \"fruit\""), on: [])

        #expect(response.data?["search"]["sections"].array == [], "response: \(response)")
    }
}
