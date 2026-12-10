import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the collection of the GraphQL catalog groups (M2 of the
/// unified namespace): `Capability.graphQLGroups`, `Registry.graphQLGroups`,
/// and the build-time refusal of a group that has a duplicate name, an
/// illegal name or an illegal version.
///
/// No package gives a group yet, so each case uses the test groups of this
/// file.
@Suite("RegistryGraphQLGroupsTests")
struct RegistryGraphQLGroupsTests {

    // MARK: - Fixtures

    /// The endpoint of each test group: a struct, so that two copies have no
    /// identity in common.
    typealias StubEndpoint = MultiToolGraphQLEndpointsTests.StubEndpoint

    /// An endpoint with an identity, as the sessions endpoint is: one
    /// instance for each directory.
    final class SharedEndpoint: GraphQLEndpoint {
        /// The name of the endpoint.
        let name: String

        /// The version of the schema of the endpoint.
        let version = "1"

        /// The scope of the endpoint.
        let scope = GraphQLEndpointScope.server

        /// The schema of the endpoint in SDL.
        let schema = "type Query { ping: String }"

        /// The name hints of the endpoint: none.
        let nameHints: [String: String] = [:]

        /// Makes an endpoint.
        ///
        /// - Parameter name: The name of the endpoint.
        init(name: String) {
            self.name = name
        }

        /// Gives an empty response: no case runs a document.
        func execute(
            query _: String,
            variables _: [String: Map],
            operationName _: String?,
            viewer _: GraphQLViewer?
        ) async throws -> String {
            "{}"
        }

        /// Gives a stream that ends at once: no case subscribes.
        func subscribe(
            query _: String,
            variables _: [String: Map],
            operationName _: String?,
            viewer _: GraphQLViewer?
        ) async throws -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { continuation in continuation.finish() }
        }
    }

    /// A plain tool that gives the groups it holds.
    struct GroupTool: Tool, GraphQLCatalogGroupProviding {
        /// The verb of the tool under the noun of its capability.
        let name: String

        /// The description the surface renders.
        let description = "A tool that gives GraphQL catalog groups."

        /// The groups of the tool.
        let graphQLGroups: [GraphQLCatalogGroup]

        /// Gives the name of the tool: no case calls it.
        func call(arguments _: NoArguments) async throws -> String {
            name
        }
    }

    /// An operation tool that gives the groups it holds. Every operation
    /// goes to the wrapped ``NotesOperationTool``.
    struct GroupOperationTool: OperationDescribing, GraphQLCatalogGroupProviding {
        /// The name of the tool. The noun of the mount replaces it on the surface.
        let name = "notesWithGroups"

        /// The tool that holds the operations and the store.
        let notes = NotesOperationTool()

        /// The groups of the tool.
        let graphQLGroups: [GraphQLCatalogGroup]

        var description: String { notes.description }

        var operationDescriptors: [OperationDescriptor] { notes.operationDescriptors }

        func call(arguments: NotesCallArguments) async throws -> String {
            try await notes.call(arguments: arguments)
        }

        func perform(_ arguments: GeneratedContent) async throws -> String {
            try await notes.perform(arguments)
        }
    }

    /// A capability over the tools it holds.
    struct GroupCapability: Capability {
        /// The noun of the capability.
        let noun: String

        /// The tools of the capability.
        let tools: [any Tool]
    }

    // MARK: - Shared test values

    /// The verb of each ``GroupTool``.
    private static let verb = "query"

    /// The name of the group that two owners give in the duplicate cases.
    private static let sharedName = "skills"

    /// The noun of the first owner in the duplicate cases.
    private static let firstOwnerNoun = "library"

    /// The noun of the second owner in the duplicate cases.
    private static let secondOwnerNoun = "notes"

    // MARK: - Helpers

    /// A test group over `endpoint`.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - endpoint: The endpoint that the group gives for each session.
    /// - Returns: The group.
    private static func group(_ name: String, over endpoint: any GraphQLEndpoint) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: name,
            scope: endpoint.scope,
            sdl: endpoint.schema,
            standardFields: GraphQLCatalogGroup.Fields(),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: name),
            fieldMarks: .none,
            descriptions: GraphQLCatalogGroup.Descriptions(
                queryType: "The queries of \(name).", mutationType: "The mutations of \(name).",
                field: "The group \(name)."),
            endpoint: { _ in endpoint })
    }

    /// A test group with its own endpoint of version `1`.
    ///
    /// - Parameter name: The name of the group.
    /// - Returns: The group.
    private static func group(_ name: String) -> GraphQLCatalogGroup {
        group(name, over: StubEndpoint(name: name, version: "1", scope: .server))
    }

    /// A capability under `noun` whose one tool gives `groups`.
    ///
    /// - Parameters:
    ///   - noun: The noun of the capability.
    ///   - groups: The groups of its tool.
    /// - Returns: The capability.
    private static func capability(_ noun: String, giving groups: [GraphQLCatalogGroup]) -> GroupCapability {
        GroupCapability(noun: noun, tools: [GroupTool(name: verb, graphQLGroups: groups)])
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

    /// A builder with two capabilities that each give a group of the name
    /// ``sharedName``, each over its own endpoint.
    ///
    /// - Returns: The builder.
    private static func twoCapabilitiesWithOneGroupName() -> MultiTool.Builder {
        MultiTool.Builder(mode: .open)
            .withCapability(capability(firstOwnerNoun, giving: [group(sharedName)]))
            .withCapability(capability(secondOwnerNoun, giving: [group(sharedName)]))
    }

    // MARK: - Collection

    @Test("the default graphQLGroups of a capability reads only the tools that give groups")
    func capabilityReadsTheGroupsOfItsTools() {
        let capability = GroupCapability(
            noun: "library", tools: [CitiesTool(), GroupTool(name: Self.verb, graphQLGroups: [Self.group("skills")])])

        #expect(capability.graphQLGroups.map(\.name) == ["skills"])
    }

    @Test("buildRegistry puts the groups of the capabilities in the registry, in capability order")
    func registryHasTheGroupsOfItsCapabilities() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(Self.capability("library", giving: [Self.group("skills")]))
            .withCapability(Self.capability("rulebook", giving: [Self.group("rules")]))
            .buildRegistry()

        #expect(registry.graphQLGroups.map(\.name) == ["skills", "rules"])
    }

    @Test("an operation tool mounted with withOperationTool gives its groups, although it renders as verbs")
    func operationToolGivesItsGroups() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: "settings", tool: GroupOperationTool(graphQLGroups: [Self.group("settings")]))
            .buildRegistry()

        #expect(registry.graphQLGroups.map(\.name) == ["settings"])
    }

    @Test("direct mode keeps the groups of the registry")
    func directModeKeepsTheGroups() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(Self.capability("library", giving: [Self.group("skills")]))
            .buildRegistry()
            .directMode()

        #expect(registry.graphQLGroups.map(\.name) == ["skills"])
    }

    // MARK: - Two groups of one name

    @Test("two groups of one name from two capabilities are refused with duplicateGroup")
    func twoGroupsOfOneNameAreRefused() throws {
        let error = try Self.buildError(of: Self.twoCapabilitiesWithOneGroupName())

        #expect(error.kind == .duplicateGroup && error.name == Self.sharedName)
    }

    @Test("the duplicateGroup error names the capability that gave the first group")
    func duplicateGroupNamesTheFirstOwner() throws {
        let error = try Self.buildError(of: Self.twoCapabilitiesWithOneGroupName())

        #expect(error.message.contains("the capability `\(Self.firstOwnerNoun)`"))
    }

    @Test("the duplicateGroup error names a host operation tool as the tool of the host")
    func duplicateGroupNamesTheHostTool() throws {
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withCapability(Self.capability(Self.firstOwnerNoun, giving: [Self.group(Self.sharedName)]))
                .withOperationTool(
                    noun: Self.secondOwnerNoun,
                    tool: GroupOperationTool(graphQLGroups: [Self.group(Self.sharedName)])))

        #expect(error.message.contains("the tool `\(Self.secondOwnerNoun)` of the host"))
    }

    @Test("one endpoint instance given two times under one group name is one group")
    func oneEndpointInstanceGivenTwoTimesIsOneGroup() throws {
        let group = Self.group(Self.sharedName, over: SharedEndpoint(name: Self.sharedName))
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(Self.capability(Self.firstOwnerNoun, giving: [group]))
            .withCapability(Self.capability(Self.secondOwnerNoun, giving: [group]))
            .buildRegistry()

        #expect(registry.graphQLGroups.map(\.name) == [Self.sharedName])
    }

    @Test("two endpoint instances of one class under one group name are refused with duplicateGroup")
    func twoEndpointInstancesOfOneClassAreRefused() throws {
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withCapability(
                    Self.capability(
                        Self.firstOwnerNoun,
                        giving: [Self.group(Self.sharedName, over: SharedEndpoint(name: Self.sharedName))]))
                .withCapability(
                    Self.capability(
                        Self.secondOwnerNoun,
                        giving: [Self.group(Self.sharedName, over: SharedEndpoint(name: Self.sharedName))])))

        #expect(error.kind == .duplicateGroup)
    }

    // MARK: - Names and versions

    @Test("a group name that is not a legal TypeScript identifier is refused with illegalGroupName")
    func illegalGroupNameIsRefused() throws {
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withCapability(Self.capability("library", giving: [Self.group("my-skills")])))

        #expect(error.kind == .illegalGroupName && error.name == "my-skills")
    }

    @Test("a group name that isValidVersionPart refuses is refused with illegalGroupName")
    func groupNameWithAVersionSeparatorIsRefused() throws {
        let name = "skills\(GraphQLCatalogGroup.versionNameSeparator)2"
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withCapability(Self.capability("library", giving: [Self.group(name)])))

        #expect(error.kind == .illegalGroupName && error.name == name)
    }

    @Test("a group version that isValidVersionPart refuses is refused with illegalGroupVersion")
    func groupVersionWithAVersionSeparatorIsRefused() throws {
        let endpoint = StubEndpoint(
            name: Self.sharedName, version: "1\(GraphQLCatalogGroup.versionGroupSeparator)2", scope: .server)
        let error = try Self.buildError(
            of: MultiTool.Builder(mode: .open)
                .withCapability(Self.capability("library", giving: [Self.group(Self.sharedName, over: endpoint)])))

        #expect(error.kind == .illegalGroupVersion && error.name == Self.sharedName)
    }
}
