import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for `MultiTool.Builder.withGraphQLGroup(_:)`: a GraphQL catalog group that no tool of this package gives, here
/// the group `elicitations` of a fake host. The group composes with the groups of the capabilities, runs a query, a
/// mutation and a subscription through the composed endpoint, is server-wide, and is listed for every session; the checks
/// of the name, the version and the duplicates refuse a wrong group at `buildRegistry()`.
@Suite("HostGraphQLGroupTests", .ownsTemporaryDirectories)
struct HostGraphQLGroupTests {
    /// The decoded response of a run.
    typealias Response = ComposedGraphQLScopeTests.Response

    /// The fake host group, and the endpoint that records its runs.
    let host = HostElicitationsEndpoint.group()

    // MARK: - Helpers

    /// A capability under `noun` whose one tool gives the group `notes` of the fixtures of the composition cases.
    ///
    /// - Returns: The capability.
    private static func notesCapability() -> RegistryGraphQLGroupsTests.GroupCapability {
        RegistryGraphQLGroupsTests.GroupCapability(
            noun: "library",
            tools: [
                RegistryGraphQLGroupsTests.GroupTool(
                    name: "query", graphQLGroups: [ComposedGraphQLSchemaFixtures.notes])
            ])
    }

    /// A registry of the capability `library` and the host group.
    ///
    /// - Parameter group: The group of the host.
    /// - Returns: The registry.
    /// - Throws: An error of `buildRegistry()`.
    private static func registry(with group: GraphQLCatalogGroup) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .withCapability(notesCapability())
            .withGraphQLGroup(group)
            .buildRegistry()
    }

    /// The error that `buildRegistry()` throws for `builder`.
    ///
    /// - Parameter builder: The builder.
    /// - Returns: The builder error.
    /// - Throws: When `buildRegistry()` throws no `MultiToolBuilderError`.
    private static func buildError(of builder: MultiTool.Builder) throws -> MultiToolBuilderError {
        let error = #expect(throws: MultiToolBuilderError.self) { try builder.buildRegistry() }
        return try #require(error)
    }

    /// The one endpoint `sah` over the groups of a registry.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The endpoint, with the gate that gives each group to the session.
    /// - Throws: An error of the composition.
    private static func endpoint(of registry: MultiTool.Registry) throws -> ComposedGraphQLEndpoint {
        try ComposedGraphQLEndpoint(groups: registry.graphQLGroups, gate: .rootRunWithNoHostRule)
    }

    /// Runs a query or a mutation on the composed endpoint, and decodes the response.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - registry: The registry of the groups.
    ///   - session: The session of the call, or `nil`.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private static func run(_ query: String, on registry: MultiTool.Registry, session: String?) async throws -> Response {
        let json = try await asRootModel {
            try await endpoint(of: registry).with(session: session, gate: .rootRunWithNoHostRule).execute(
                query: query, variables: [:], operationName: nil, viewer: nil)
        }
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// Calls the model tool `graphql` of a registry in the context of a new session.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - registry: The registry.
    /// - Returns: The response.
    /// - Throws: A fault of the call, or a response that does not decode.
    private static func callGraphQLTool(_ query: String, on registry: MultiTool.Registry) async throws -> Response {
        let tool = try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
        let json = try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: query)) }
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    /// The query of the list of the elicitations.
    private static let listQuery = "{ elicitations { list(first: 1) { items { id sessionId state } nextCursor } } }"

    /// The mutation that answers an elicitation.
    private static let answerMutation =
        #"mutation { elicitations { answer(input: {id: "e1", action: "accept"}) { id state } } }"#

    // MARK: - The seam

    @Test("withGraphQLGroup puts the group in the registry, after the groups of the capabilities")
    func groupIsInTheRegistryAfterTheCapabilityGroups() throws {
        let registry = try Self.registry(with: host.group)

        #expect(registry.graphQLGroups.map(\.name) == ["notes", HostElicitationsEndpoint.groupName])
    }

    @Test("a builder with only a host group builds a registry with that one group")
    func hostGroupAloneBuilds() throws {
        let registry = try MultiTool.Builder(mode: .open).withGraphQLGroup(host.group).buildRegistry()

        #expect(registry.graphQLGroups.map(\.name) == [HostElicitationsEndpoint.groupName])
    }

    @Test("a host group has no tool in the catalog of the registry")
    func hostGroupHasNoTool() throws {
        let registry = try MultiTool.Builder(mode: .open).withGraphQLGroup(host.group).buildRegistry()

        #expect(registry.surface.entries.isEmpty)
    }

    @Test("a rebuild of the registry source keeps the host group")
    func rebuildKeepsTheHostGroup() async throws {
        let builder = MultiTool.Builder(mode: .open).withGraphQLGroup(host.group)

        let rebuilt = try await builder.registrySource.rebuildRegistry()

        #expect(rebuilt.graphQLGroups.map(\.name) == [HostElicitationsEndpoint.groupName])
    }

    // MARK: - The checks

    @Test("two host groups of one name are refused with duplicateGroup")
    func twoHostGroupsOfOneNameAreRefused() throws {
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withGraphQLGroup(host.group)
                .withGraphQLGroup(HostElicitationsEndpoint.group().group))

        #expect(error.kind == .duplicateGroup && error.name == HostElicitationsEndpoint.groupName)
    }

    @Test("the duplicateGroup error of a host group names the host")
    func duplicateGroupNamesTheHost() throws {
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withGraphQLGroup(host.group)
                .withGraphQLGroup(HostElicitationsEndpoint.group().group))

        #expect(error.message.contains(MultiTool.RegistrySource.hostGroupOwner))
    }

    @Test("a host group with the name of the group of a capability is refused with duplicateGroup")
    func hostGroupClashingWithACapabilityGroupIsRefused() throws {
        var clashing = HostElicitationsEndpoint.group().group
        clashing.name = "notes"

        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open).withCapability(Self.notesCapability()).withGraphQLGroup(clashing))

        #expect(error.kind == .duplicateGroup && error.name == "notes")
    }

    @Test("the duplicateGroup error names the capability and the host")
    func duplicateGroupNamesTheCapabilityAndTheHost() throws {
        var clashing = HostElicitationsEndpoint.group().group
        clashing.name = "notes"

        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open).withCapability(Self.notesCapability()).withGraphQLGroup(clashing))

        #expect(
            error.message.contains("the capability `library`")
                && error.message.contains(MultiTool.RegistrySource.hostGroupOwner))
    }

    @Test("a host group that is given two times with one endpoint instance is one group")
    func oneEndpointInstanceGivenTwoTimesIsOneGroup() throws {
        let endpoint = RegistryGraphQLGroupsTests.SharedEndpoint(name: HostElicitationsEndpoint.groupName)
        var group = host.group
        group.endpoint = { _ in endpoint }

        let registry = try MultiTool.Builder(mode: .open).withGraphQLGroup(group).withGraphQLGroup(group).buildRegistry()

        #expect(registry.graphQLGroups.map(\.name) == [HostElicitationsEndpoint.groupName])
    }

    @Test("a host group name that is not a legal TypeScript identifier is refused with illegalGroupName")
    func illegalHostGroupNameIsRefused() throws {
        var group = host.group
        group.name = "needs-input"

        let error = try Self.buildError(of: MultiTool.Builder(mode: .open).withGraphQLGroup(group))

        #expect(error.kind == .illegalGroupName && error.name == "needs-input")
    }

    @Test("a host group version that isValidVersionPart refuses is refused with illegalGroupVersion")
    func illegalHostGroupVersionIsRefused() throws {
        let group = HostElicitationsEndpoint.group(version: "1\(GraphQLCatalogGroup.versionGroupSeparator)2").group

        let error = try Self.buildError(of: MultiTool.Builder(mode: .open).withGraphQLGroup(group))

        #expect(error.kind == .illegalGroupVersion && error.name == HostElicitationsEndpoint.groupName)
    }

    @Test("the illegalGroupVersion error of a host group names the host")
    func illegalVersionNamesTheHost() throws {
        let group = HostElicitationsEndpoint.group(version: "1\(GraphQLCatalogGroup.versionGroupSeparator)2").group

        let error = try Self.buildError(of: MultiTool.Builder(mode: .open).withGraphQLGroup(group))

        #expect(error.message.contains(MultiTool.RegistrySource.hostGroupOwner))
    }

    // MARK: - The composition

    @Test("the host group composes with a capability group: the standard types merge with no typeClash")
    func hostGroupComposesWithACapabilityGroup() throws {
        let registry = try Self.registry(with: host.group)

        let sdl = try ComposedGraphQLSchema(groups: registry.graphQLGroups).sdl

        #expect(sdl.contains("ElicitationPage") && sdl.contains("EmptyTrashElicitationsInput"))
    }

    @Test("the composed schema has the group elicitations as a field of the query and of the mutation")
    func composedSchemaHasTheGroupFields() throws {
        let registry = try Self.registry(with: host.group)

        let sdl = try ComposedGraphQLSchema(groups: registry.graphQLGroups).sdl

        #expect(sdl.contains("elicitations: ElicitationsQuery") && sdl.contains("elicitations: ElicitationsMutation"))
    }

    @Test("the item of the host group links its session with the plain field sessionId")
    func itemLinksItsSessionByID() throws {
        let sdl = try ComposedGraphQLSchema(groups: Self.registry(with: host.group).graphQLGroups).sdl

        #expect(sdl.contains("sessionId: ID!"))
    }

    @Test("a standard type of the host group that differs from the same type of a capability group is refused with typeClash")
    func differentStandardTypeIsRefused() throws {
        let differentPage = HostElicitationsEndpoint.sdl.replacingOccurrences(
            of: "nextCursor: String", with: "nextCursor: String\n  total: Int")
        let other = ComposedGraphQLSchemaFixtures.group(
            "inbox",
            sdl: "type Query { inbox: ElicitationPage! }\ntype ElicitationPage { items: [String!]! }",
            fields: GraphQLCatalogGroup.Fields(query: [GraphQLCatalogGroup.Standard.list: "inbox"]))
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(
                RegistryGraphQLGroupsTests.GroupCapability(
                    noun: "library",
                    tools: [RegistryGraphQLGroupsTests.GroupTool(name: "query", graphQLGroups: [other])])
            )
            .withGraphQLGroup(HostElicitationsEndpoint.group(sdl: differentPage).group)
            .buildRegistry()

        #expect(throws: GraphQLCompositionError.typeClash(type: "ElicitationPage", groups: ["elicitations", "inbox"])) {
            try ComposedGraphQLSchema(groups: registry.graphQLGroups)
        }
    }

    // MARK: - The runs

    @Test("a query of the host group runs through the composed endpoint with no session, with no SESSION_REQUIRED")
    func queryRunsWithNoSession() async throws {
        let response = try await Self.run(Self.listQuery, on: Self.registry(with: host.group), session: nil)

        #expect(response.firstCode == nil && response.data?["elicitations"]["list"]["items"][0]["id"] == "e1")
    }

    @Test("a query of the host group gives the session of an item as the plain id")
    func queryGivesTheSessionId() async throws {
        let response = try await Self.run(Self.listQuery, on: Self.registry(with: host.group), session: "session-7")

        #expect(response.data?["elicitations"]["list"]["items"][0]["sessionId"] == "s1")
    }

    @Test("a query of the host group is one package document")
    func queryIsOnePackageDocument() async throws {
        _ = try await Self.run(Self.listQuery, on: Self.registry(with: host.group), session: nil)

        #expect(host.endpoint.documents.current == ["query { list: elicitations(first: 1) { items { id sessionId state } nextCursor } }"])
    }

    @Test("a mutation answer of the host group runs through the composed endpoint")
    func mutationRuns() async throws {
        let response = try await Self.run(Self.answerMutation, on: Self.registry(with: host.group), session: nil)

        #expect(response.firstCode == nil && response.data?["elicitations"]["answer"]["state"] == "answered")
    }

    @Test("the host endpoint of the group gets the session of the call")
    func hostEndpointGetsTheSession() async throws {
        _ = try await Self.run(Self.listQuery, on: Self.registry(with: host.group), session: "session-7")

        #expect(host.endpoint.sessions.current.last.flatMap { $0 } == "session-7")
    }

    @Test("the host endpoint of the group gets nil for a call with no session")
    func hostEndpointGetsNoSession() async throws {
        _ = try await Self.run(Self.listQuery, on: Self.registry(with: host.group), session: nil)

        #expect(host.endpoint.sessions.current.allSatisfy { session in session == nil })
    }

    @Test("a subscription to the feed of the host group passes its events through the composed endpoint")
    func subscriptionPassesTheEventsThrough() async throws {
        let registry = try Self.registry(with: host.group)
        let stream = try await Self.endpoint(of: registry).with(session: nil, gate: .rootRunWithNoHostRule).subscribe(
            query: "subscription { elicitationsChanged { cursor id event } }", variables: [:], operationName: nil,
            viewer: nil)
        var iterator = stream.makeAsyncIterator()
        let event = try JSONDecoder().decode(Response.self, from: Data(try #require(try await iterator.next()).utf8))

        #expect(event.data?["elicitationsChanged"]["event"] == "opened")
    }

    // MARK: - The scope

    @Test("a host group of scope sessionFolder keeps its scope: a call with no session gives SESSION_REQUIRED")
    func sessionFolderHostGroupKeepsItsScope() async throws {
        let group = HostElicitationsEndpoint.group(scope: .sessionFolder).group

        let response = try await Self.run(
            Self.listQuery, on: MultiTool.Builder(mode: .open).withGraphQLGroup(group).buildRegistry(), session: nil)

        #expect(response.firstCode == ComposedGraphQLRefusal.sessionRequiredCode)
    }

    @Test("every session has the host group: the group set of the tool graphql lists it")
    func everySessionHasTheHostGroup() throws {
        let surface = MultiTool.GraphQLSurface(registry: try Self.registry(with: host.group))

        #expect(surface.sessionGroups == ["notes", HostElicitationsEndpoint.groupName])
    }

    @Test("the model tool graphql runs the host group for a session, with no UNKNOWN_GROUP and no SESSION_REQUIRED")
    func graphQLToolRunsTheHostGroup() async throws {
        let response = try await Self.callGraphQLTool(Self.listQuery, on: Self.registry(with: host.group))

        #expect(response.firstCode == nil && response.data?["elicitations"]["list"]["items"][0]["id"] == "e1")
    }

    @Test("the model tool graphql runs the host group for a second session too")
    func graphQLToolRunsTheHostGroupForAnotherSession() async throws {
        let registry = try Self.registry(with: host.group)

        _ = try await Self.callGraphQLTool(Self.listQuery, on: registry)
        let response = try await Self.callGraphQLTool(Self.listQuery, on: registry)

        #expect(response.firstCode == nil)
    }

    @Test("the description of the model tool graphql has the map line of the host group")
    func descriptionHasTheMapLine() throws {
        let registry = try Self.registry(with: host.group)
        let tool = try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)

        #expect(tool.description.contains(host.group.mapLine))
    }

    // MARK: - The rule of the host

    @Test("a rule of the host that selects the graphql call denies the mutation answer as one call")
    func ruleDeniesTheAnswerAsOneGraphQLCall() async throws {
        let rule = PersonRule(paths: [MultiTool.graphQLPath])
        let registry = try MultiTool.Builder(mode: .open)
            .withGraphQLGroup(host.group)
            .withInnerCallCheck(rule.check)
            .buildRegistry()
        let runCode = try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? MultiTool }.first)
        let answer = #"mutation { elicitations { answer(input: {id: \"e1\", action: \"accept\"}) { id } } }"#

        let output = try await runCode.call(
            arguments: RunCodeArguments(
                code: "try { await tools.graphql(\"\(answer)\"); return \"ran\"; } catch (error) { return String(error); }"))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("a rule of the host that allows the graphql call lets a model answer, and the rule saw one call with the document")
    func allowedRuleLetsAModelAnswer() async throws {
        let seen = RecordedTexts()
        let check: InnerCallCheck = { call in
            seen.append(call.path + " " + call.argumentsJSON)
            return .allow
        }
        let registry = try MultiTool.Builder(mode: .open)
            .withGraphQLGroup(host.group)
            .withInnerCallCheck(check)
            .buildRegistry()
        let runCode = try #require(try registry.makeSessionTools(selection: nil).compactMap { $0 as? MultiTool }.first)
        let answer = #"mutation { elicitations { answer(input: {id: \"e1\", action: \"accept\"}) { state } } }"#

        let output = try await runCode.call(
            arguments: RunCodeArguments(code: "return (await tools.graphql(\"\(answer)\")).elicitations.answer.state;"))

        #expect(output == "\"answered\"" && seen.current.count == 1 && seen.current[0].contains("answer("))
    }
}
