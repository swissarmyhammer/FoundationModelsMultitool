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
    /// - Parameter apples: What the `apples` package does besides its rows. The default does nothing more.
    /// - Returns: The groups, the `zebras` group first, so that a case sees the order of the names.
    /// - Throws: An error of the schema builder of a package.
    func applesAndZebras(
        apples: UnifiedSearchThingOptions = UnifiedSearchThingOptions()
    ) throws -> [GraphQLCatalogGroup] {
        [
            try UnifiedSearchGroups.group("zebras", noun: "zebra", titles: ["Zed"], probe: probe),
            try UnifiedSearchGroups.group(
                "apples", noun: "apple", titles: ["Fuji", "Gala"], probe: probe, options: apples),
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

    /// Gives the options of a test search package.
    ///
    /// - Parameter change: The change of the default options.
    /// - Returns: The options.
    static func options(_ change: (inout UnifiedSearchThingOptions) -> Void) -> UnifiedSearchThingOptions {
        var options = UnifiedSearchThingOptions()
        change(&options)
        return options
    }

    /// Gives the options of a test search package with some values.
    ///
    /// - Parameters:
    ///   - fails: `true` when the search fails. The default is `false`.
    ///   - unknownKeys: The filter keys that no item has. The default has none.
    ///   - scope: The scope of the group. The default is ``GraphQLEndpointScope/server``.
    ///   - fieldMarks: The marks of the package. The default has none.
    /// - Returns: The options.
    static func options(
        fails: Bool = false, unknownKeys: [String] = [], scope: GraphQLEndpointScope = .server,
        fieldMarks: GraphQLFieldMarks = .none
    ) -> UnifiedSearchThingOptions {
        options { options in
            options.fails = fails
            options.unknownKeys = unknownKeys
            options.scope = scope
            options.fieldMarks = fieldMarks
        }
    }

    /// Gives the code of each error of a response, in the order of the errors.
    ///
    /// - Parameter response: The response.
    /// - Returns: The codes, or none when the response has no error.
    static func codes(of response: Response) -> [String] {
        (response.errors ?? []).map { error in error["extensions"]["code"].string ?? "" }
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

    @Test("a fragment on the types of the result reads their fields")
    func fragmentsReadTheFieldsOfTheResult() async throws {
        let response = try await run(
            "{ search(query: \"fruit\") { ...result } } fragment result on SearchResult { sections { ...section } } "
                + "fragment section on SearchSection { noun rows { ... on SearchRow { title } } }",
            on: try applesAndZebras())

        #expect(Self.shortForms(of: response) == ["apple:-:Fuji,Gala", "zebra:-:Zed"], "response: \(response)")
    }

    @Test("two aliased selections of search in one document each give their own sections")
    func twoSearchSelectionsGiveTheirOwnSections() async throws {
        let response = try await run(
            "{ a: search(query: \"fruit\", nouns: [\"apple\"]) { sections { noun } } "
                + "z: search(query: \"fruit\", nouns: [\"zebra\"]) { sections { noun } } }",
            on: try applesAndZebras())

        #expect(
            [response.data?["a"]["sections"][0]["noun"].string, response.data?["z"]["sections"][0]["noun"].string]
                == ["apple", "zebra"],
            "response: \(response)")
    }

    @Test("a document with search and a group selection gives the data of both")
    func searchAndAGroupSelectionRunTogether() async throws {
        let response = try await run(
            "{ search(query: \"fruit\", nouns: [\"zebra\"]) { sections { noun } } "
                + "apples { search(query: \"fruit\") { total } } }",
            on: try applesAndZebras())

        let noun = response.data?["search"]["sections"][0]["noun"].string
        let total = response.data?["apples"]["search"]["total"].int.map { total in String(total) }

        #expect([noun, total] == ["zebra", "2"], "response: \(response)")
    }

    // MARK: - What a group gives besides its rows

    @Test("a warning of the search of a group goes into the response")
    func groupWarningReachesTheResponse() async throws {
        let response = try await run(
            Self.search("query: \"fruit\""),
            on: try applesAndZebras(apples: Self.options { options in options.warning = "Fuji is late." }))

        #expect(
            response.extensions?["warnings"][0]["message"].string == "In the group `apples`: Fuji is late.",
            "response: \(response)")
    }

    @Test("a notice of the search of a group goes into the response in the path query.search, also under an alias")
    func groupNoticeHasThePathOfSearch() async throws {
        let groups = try applesAndZebras(apples: Self.options { options in options.notesAChange = true })

        let json = try await asRootModel {
            try await ComposedGraphQLSchema(groups: groups).execute(
                query: "{ found: search(query: \"fruit\") { sections { noun } } }", viewer: nil,
                session: Self.session, gate: .rootRunWithNoHostRule)
        }

        #expect(try PersonNotice.notices(inResponse: json).map(\.groupPath) == ["query.search"], "response: \(json)")
    }

    @Test("the other extensions keys of the search of a group go under the response key of search and the group")
    func groupExtensionsReachTheResponse() async throws {
        let response = try await run(
            Self.search("query: \"fruit\""),
            on: try applesAndZebras(apples: Self.options { options in options.transaction = "t1" }))

        #expect(
            response.extensions?["groups"]["search"]["apples"][CompositionContext.transactionKey].string == "t1",
            "response: \(response)")
    }

    @Test("a search field that can be null and fails gives the code of its error in its section")
    func nullableFailingSearchGivesItsCode() async throws {
        let groups = try applesAndZebras(
            apples: Self.options { options in
                options.nullable = true
                options.fails = true
            })

        let response = try await run(Self.search("query: \"fruit\""), on: groups)

        #expect(
            Self.shortForms(of: response) == ["apple:\(UnifiedSearchThingFailure.failureCode):", "zebra:-:Zed"],
            "response: \(response)")
    }

    @Test("a close of the schema during a call gives ENDPOINT_CLOSED in each section and in each group selection")
    func closeDuringACallGivesClosedSections() async throws {
        let composed = try ComposedGraphQLSchema(
            groups: try applesAndZebras(apples: Self.options(fieldMarks: UnifiedSearchGroups.applesMarks)))
        let closing = ClosingCheck(schema: composed)

        let json = try await composed.execute(
            query: "{ search(query: \"fruit\", nouns: [\"zebra\"]) \(Self.selection) "
                + "apples { search(query: \"fruit\") { total } } }",
            viewer: ComposedGraphQLPrePassTests.person, session: Self.session, gate: .rootRun(checks: [closing]))
        let response = try JSONDecoder().decode(Response.self, from: Data(json.utf8))

        #expect(
            Self.shortForms(of: response) + Self.codes(of: response)
                == ["zebra:\(ComposedGraphQLEndpointClosed.closedCode):", ComposedGraphQLEndpointClosed.closedCode],
            "response: \(response)")
    }

    /// A check of the gate that closes the composed schema when it checks a field: so the close comes after the call
    /// opened its groups and before the fan-out runs.
    final class ClosingCheck: GraphQLFieldCheck {
        /// The schema that the check closes.
        let schema: ComposedGraphQLSchema

        /// Makes the check.
        ///
        /// - Parameter schema: The schema that the check closes.
        init(schema: ComposedGraphQLSchema) {
            self.schema = schema
        }

        /// Closes the schema, and lets the field run.
        func check(_: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            schema.close()
            return nil
        }
    }

    // MARK: - The gate

    @Test("a group that the gate denies gives its section with the coded error and no rows")
    func deniedGroupGivesItsSectionWithTheError() async throws {
        let check = ComposedGraphQLPrePassTests.RecordingCheck(denial: ComposedGraphQLPrePassTests.denial)

        let response = try await run(
            Self.search("query: \"fruit\""),
            on: try applesAndZebras(apples: Self.options(fieldMarks: UnifiedSearchGroups.applesMarks)),
            gate: .rootRun(checks: [check]))

        #expect(
            Self.shortForms(of: response) == ["apple:\(ComposedGraphQLPrePassTests.ruleDeniedCode):", "zebra:-:Zed"],
            "response: \(response)")
    }

    @Test(
        "a search of a session whose folder the viewer cannot see gives the denial of the folder, and nothing else",
        arguments: [
            "query: \"fruit\"", "query: \"fruit\", nouns: [\"apple\"]", "query: \"fruit\", nouns: [\"zebra\"]",
            "query: \"fruit\", nouns: [\"pear\"]", "query: \"is:trashed\"",
        ])
    func hiddenFolderRefusesTheSearch(arguments: String) async throws {
        let gate = ComposedGraphQLPrePassTests.hiddenFolderGate(
            checks: [ComposedGraphQLPrePassTests.RecordingCheck(denial: ComposedGraphQLPrePassTests.ruleDenial)],
            sessionGroups: ["apples", "zebras"])
        let apples = Self.options(scope: .sessionFolder, fieldMarks: UnifiedSearchGroups.applesMarks)

        let response = try await run(Self.search(arguments), on: try applesAndZebras(apples: apples), gate: gate)

        #expect(
            response.errorTexts == ComposedGraphQLPrePassTests.hiddenFolderErrors && response.data == nil,
            "response: \(response)")
    }

    @Test("a search of server groups only, of a session that the viewer cannot see, gives the denial of the folder")
    func hiddenSessionRefusesASearchOfServerGroups() async throws {
        let gate = ComposedGraphQLPrePassTests.hiddenFolderGate()

        let response = try await run(Self.search("query: \"fruit\""), on: try applesAndZebras(), gate: gate)

        #expect(
            response.errorTexts == ComposedGraphQLPrePassTests.hiddenFolderErrors && response.data == nil,
            "response: \(response)")
    }

    @Test("a group that the gate denies does not fail the call")
    func deniedGroupDoesNotFailTheCall() async throws {
        let check = ComposedGraphQLPrePassTests.RecordingCheck(denial: ComposedGraphQLPrePassTests.denial)

        let response = try await run(
            Self.search("query: \"fruit\""),
            on: try applesAndZebras(apples: Self.options(fieldMarks: UnifiedSearchGroups.applesMarks)),
            gate: .rootRun(checks: [check]))

        #expect(response.errors == nil, "response: \(response)")
    }

    @Test("the error of the search of one group goes in its section, and the other sections stay")
    func packageErrorGoesInItsSection() async throws {
        let groups = [
            try UnifiedSearchGroups.group(
                "apples", noun: "apple", titles: ["Fuji"], probe: probe, options: Self.options(fails: true)),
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
            Self.search("query: \"fruit\""), on: try applesAndZebras(apples: Self.options(scope: .sessionFolder)),
            session: nil)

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

    @Test("the error of an unknown noun names only the nouns of the session")
    func unknownNounNamesTheNounsOfTheSession() async throws {
        let response = try await run(
            Self.search("query: \"fruit\", nouns: [\"pear\"]"), on: try applesAndZebras(),
            gate: .rootRun(sessionGroups: ["zebras"]))

        #expect(
            Self.sections(of: response).first?["error"]["message"].string
                == "The search has no noun pear. The nouns to search are: zebra.",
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

    @Test(
        "after with not exactly one noun in nouns gives one error, INVALID_CURSOR",
        arguments: ["", ", nouns: [\"apple\", \"zebra\"]"])
    func afterNeedsExactlyOneNoun(nouns: String) async throws {
        let response = try await run(Self.search("query: \"fruit\", after: \"1\"\(nouns)"), on: try applesAndZebras())

        #expect(Self.codes(of: response) == [PageError.invalidCursor.code], "response: \(response)")
    }

    @Test("first below 1 gives one error, INVALID_PAGE_SIZE")
    func firstBelowOneIsRefusedOneTime() async throws {
        let response = try await run(Self.search("query: \"fruit\", first: 0"), on: try applesAndZebras())

        #expect(Self.codes(of: response) == [PageError.pageSizeBelowOne.code], "response: \(response)")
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
                "apples", noun: "apple", titles: ["Fuji"], probe: probe,
                options: Self.options(unknownKeys: ["color", "size"])),
            try UnifiedSearchGroups.group(
                "zebras", noun: "zebra", titles: [], probe: probe, options: Self.options(unknownKeys: ["size"])),
        ]

        let response = try await run(Self.search("query: \"fruit\""), on: groups)

        #expect(response.data?["search"]["unknownKeys"].array?.compactMap(\.string) == ["size"])
    }

    // MARK: - The query

    @Test("a query that does not parse gives one error, INVALID_QUERY")
    func badQueryIsRefusedOneTime() async throws {
        let response = try await run(Self.search("query: \") fuji\""), on: try applesAndZebras())

        #expect(Self.codes(of: response) == [SearchQueryError.code], "response: \(response)")
    }

    @Test("the error of a query that does not parse gives the place of the problem")
    func badQueryGivesThePlace() async throws {
        let response = try await run(Self.search("query: \") fuji\""), on: try applesAndZebras())

        let extensions = response.errors?.first?["extensions"]

        #expect([extensions?["start"].int, extensions?["end"].int] == [0, 1], "response: \(response)")
    }

    @Test("a query that does not parse runs no group")
    func badQueryRunsNoGroup() async throws {
        _ = try await run(Self.search("query: \") fuji\""), on: try applesAndZebras())

        #expect(probe.current.runs.isEmpty)
    }

    @Test("a query that asks for the Trash gives one error, INVALID_QUERY")
    func trashQueryIsRefusedOneTime() async throws {
        let response = try await run(Self.search("query: \"is:trashed\""), on: try applesAndZebras())

        #expect(Self.codes(of: response) == [SearchQueryError.code], "response: \(response)")
    }

    @Test("the refusal of a query that asks for the Trash gives the GraphQL corrective of each group")
    func trashRefusalGivesEachCorrective() async throws {
        let response = try await run(Self.search("query: \"is:trashed\""), on: try applesAndZebras())

        #expect(
            response.firstCorrection
                == [Trash.searchCorrective(group: "apples"), Trash.searchCorrective(group: "zebras")]
                .joined(separator: " "),
            "response: \(response)")
    }

    @Test("a query that asks for the Trash runs no group")
    func trashQueryRunsNoGroup() async throws {
        _ = try await run(Self.search("query: \"is:trashed\""), on: try applesAndZebras())

        #expect(probe.current.runs.isEmpty)
    }

    // MARK: - The secret value door

    @Test("a model's search call whose variables give a secret value gets SECRET_VALUE_REFUSED before the fan-out")
    func secretValueIsRefused() async throws {
        let response = try await run(
            Self.search("query: \"fruit\""), variables: Self.secretVariables, on: try applesAndZebras(), viewer: nil)

        #expect(response.firstCode == MCPServersRefusal.secretValueRefused.code, "response: \(response)")
    }

    @Test("a model's search call whose variables give a secret value runs no group")
    func secretValueRunsNoGroup() async throws {
        _ = try await run(
            Self.search("query: \"fruit\""), variables: Self.secretVariables, on: try applesAndZebras(), viewer: nil)

        #expect(probe.current.runs.isEmpty)
    }

    @Test("the search of each group runs with the viewer of the call: a model gets PERSON_ONLY in a section")
    func eachSectionRunsWithTheViewerOfTheCall() async throws {
        let groups = try applesAndZebras(apples: Self.options(fieldMarks: UnifiedSearchGroups.applesPersonOnlyMarks))

        let response = try await run(Self.search("query: \"fruit\""), on: groups, viewer: nil)

        #expect(
            Self.shortForms(of: response) == ["apple:\(GraphQLFieldDenial.personOnlyCode):", "zebra:-:Zed"],
            "response: \(response)")
    }

    /// The variables of a call that give a field of a secret value. The search document does not declare them: a
    /// search document has no input object, so a secret value can only come in an extra variable.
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

    @Test("the composer refuses a package type with the name of a shared type of search and another definition")
    func sharedTypeClashIsRefused() throws {
        let group = UnifiedSearchGroups.staticGroup(
            "labels", noun: "label", searchField: "labels: [String!]!", sharedTypes: "type SearchRow { id: ID! }")

        #expect(
            throws: GraphQLCompositionError.sharedTypeClash(
                type: ComposedUnifiedSearch.rowTypeName, group: "labels", rootField: ComposedUnifiedSearch.fieldName)
        ) {
            try ComposedGraphQLSchema(groups: [group])
        }
    }

    @Test(
        "a group whose search field does not fit the unified search is not a search group",
        arguments: [
            "searchThings(query: String!, first: Int!, after: String): ThingSearchPage!",
            "searchThings(query: ID!, first: Int, after: String): ThingSearchPage!",
            "searchThings(query: String!, first: Int, after: String, folder: String!): ThingSearchPage!",
            "searchThings(query: String!, first: Int): ThingSearchPage!",
        ])
    func unfitSearchFieldIsNotASearchGroup(searchField: String) throws {
        let composed = try ComposedGraphQLSchema(
            groups: [UnifiedSearchGroups.staticGroup("things", noun: "thing", searchField: searchField)])

        #expect(composed.unifiedSearch.groups.isEmpty)
    }

    @Test("a group whose search page has a field of another type is not a search group")
    func unfitSearchPageIsNotASearchGroup() throws {
        let group = UnifiedSearchGroups.staticGroup(
            "things", noun: "thing",
            searchField: "searchThings(query: String!, first: Int, after: String): ThingSearchPage!",
            pageDefinition: "type ThingSearchPage { rows: [SearchRow!]! nextCursor: String total: String "
                + "unknownKeys: [String!]! }")

        #expect(try ComposedGraphQLSchema(groups: [group]).unifiedSearch.groups.isEmpty)
    }

    @Test("a group whose search field fits the unified search is a search group")
    func fitSearchFieldIsASearchGroup() throws {
        let group = UnifiedSearchGroups.staticGroup(
            "things", noun: "thing",
            searchField: "searchThings(query: String!, first: Int = 10, after: String, folder: String): "
                + "ThingSearchPage!")

        #expect(try ComposedGraphQLSchema(groups: [group]).unifiedSearch.groups.map(\.name) == ["things"])
    }

    @Test("the composed Query has the root field search")
    func composedQueryHasTheSearchField() throws {
        let composed = try ComposedGraphQLSchema(groups: try applesAndZebras())

        #expect(try composed.schema.queryType?.fields()[ComposedUnifiedSearch.fieldName] != nil)
    }

    @Test("the schema-only groups of this package give the search groups files, mcpServers and sessions")
    func schemaOnlyGroupsComposeTheSearch() throws {
        let groups = [
            try FilesGraph.schemaOnlyGroup(), try MCPServersGraph.schemaOnlyGroup(),
            try SessionsGraph.schemaOnlyGroup(), try SnapshotsGraph.schemaOnlyGroup(),
        ]

        let composed = try ComposedGraphQLSchema(groups: groups)

        #expect(
            composed.unifiedSearch.groups.map(\.name)
                == [FilesGraph.endpointName, MCPServersGraph.endpointName, SessionsGraph.endpointName])
    }

    @Test("the root field search runs with no group")
    func searchRunsWithNoGroup() async throws {
        let response = try await run(Self.search("query: \"fruit\""), on: [])

        #expect(response.data?["search"]["sections"].array == [], "response: \(response)")
    }
}
