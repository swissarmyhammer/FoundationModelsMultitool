import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the schema that the gate of the composed schema checks a package document against (card ^6f2mhfh): the
/// schema that runs the documents of the package, else the schema from the SDL of its group.
@Suite("ComposedGraphQLGateSchemaTests")
struct ComposedGraphQLGateSchemaTests {
    /// A mutation that leaves out `due`, an optional input of a custom scalar.
    private static let addWithNoDue = #"mutation { tasks { add(input: {title: "a"}) { title } } }"#

    /// The response of a run.
    private typealias Response = ComposedGraphQLEndpointTests.Response

    /// The probe of the case.
    let probe = CompositionProbe()

    /// The check of the gate of the case, which lets each field run.
    let check = ComposedGraphQLPrePassTests.RecordingCheck()

    /// Gives the endpoint `sah` over the `tasks` group, with ``check`` as the check of its gate.
    ///
    /// - Parameter givesExecutableSchema: `true` when the endpoint of the group gives the schema that runs its
    ///   documents.
    /// - Returns: The endpoint.
    /// - Throws: An error of a build.
    private func composed(givesExecutableSchema: Bool) throws -> ComposedGraphQLEndpoint {
        try ComposedGraphQLEndpoint(
            groups: [try GateSchemaTasks.group(probe: probe, givesExecutableSchema: givesExecutableSchema)],
            gate: .rootRun(checks: [check]))
    }

    /// Runs ``addWithNoDue`` through the composer.
    ///
    /// - Parameter givesExecutableSchema: As for ``composed(givesExecutableSchema:)``.
    /// - Returns: The response.
    /// - Throws: A fault of the run, or a response that does not decode.
    private func add(givesExecutableSchema: Bool) async throws -> Response {
        let json = try await composed(givesExecutableSchema: givesExecutableSchema).execute(
            query: Self.addWithNoDue, variables: [:], operationName: nil,
            viewer: ComposedGraphQLPrePassTests.person)
        return try JSONDecoder().decode(Response.self, from: Data(json.utf8))
    }

    @Test("a mutation that leaves out an optional custom scalar input runs its package")
    func leftOutCustomScalarRuns() async throws {
        let response = try await add(givesExecutableSchema: true)

        #expect(response.errors == nil, "errors: \(response.errors ?? [])")
        #expect(probe.current.writes == ["tasks.add a"])
    }

    @Test("the check of the gate gets the arguments of that mutation with no key for the input that is left out")
    func theCheckGetsNoKeyForTheLeftOutInput() async throws {
        _ = try await add(givesExecutableSchema: true)

        #expect(check.works.map(\.fieldArgumentsJSON) == [#"{"title":"a"}"#])
    }

    @Test("with no executable schema, the schema from the SDL refuses that mutation")
    func theSDLSchemaRefuses() async throws {
        let response = try await add(givesExecutableSchema: false)

        #expect(response.firstCode == GraphQLFieldDenial.cannotCheckCode)
        #expect(probe.current.runs.isEmpty)
    }

    /// The composed schema is built from SDL, so a gate put on the composed endpoint itself still cannot trust the
    /// absent input. The gate fails closed.
    @Test("a gate on the composed endpoint itself refuses that mutation: its schema is from SDL")
    func aGateOnTheComposedEndpointRefuses() async throws {
        let endpoint = try composed(givesExecutableSchema: true)

        let denial = await GraphQLGate.check(
            query: Self.addWithNoDue, variables: [:], operationName: nil,
            endpoint: MutationGateEndpoint(base: endpoint, fieldMarks: GateSchemaTasks.composedMarks),
            schema: GraphQLGateSchema(endpoint: endpoint), viewer: ComposedGraphQLPrePassTests.person,
            checks: [check], isChildRun: false, refusesUnknownCaller: true, nameHints: [:])

        #expect(denial?.code == GraphQLFieldDenial.cannotCheckCode, "denial: \(String(describing: denial))")
    }
}

// MARK: - The tasks package

/// A package with a mutation whose input has an optional field of a custom scalar.
enum GateSchemaTasks {
    /// A task of the package.
    struct Item: Codable, Sendable {
        /// The title of the task.
        let title: String
    }

    /// The input of `addTask`.
    struct AddInput: Codable, Sendable {
        /// The title of the new task.
        let title: String

        /// The time when the task is due, a value of the `DateTime` scalar, or `nil`.
        let due: DateTime?
    }

    /// The resolver of the package.
    struct Resolver: Sendable {
        /// The probe of the case.
        let probe: CompositionProbe

        /// Resolves `Query.tasks`.
        func tasks(context _: CompositionContext, arguments _: Graphiti.NoArguments) -> [Item] {
            []
        }

        /// Resolves `Mutation.addTask`, and records the write.
        func addTask(context _: CompositionContext, arguments: CompositionInputArguments<AddInput>) -> Item {
            probe.record { records in records.writes.append("tasks.add \(arguments.input.title)") }
            return Item(title: arguments.input.title)
        }
    }

    /// The Graphiti engine of the package.
    struct Engine: API {
        /// The root resolver.
        let resolver: Resolver

        /// The schema.
        let schema: Schema<Resolver, CompositionContext>

        /// Makes the engine.
        ///
        /// - Parameter resolver: The root resolver.
        /// - Throws: An error of the schema builder.
        init(resolver: Resolver) throws {
            self.resolver = resolver
            schema = try SchemaBuilder(Resolver.self, CompositionContext.self)
                .addToolkitScalars()
                .add {
                    Type(Item.self, as: "TaskItem") {
                        Field("title", at: \.title)
                    }
                    Input(AddInput.self, as: "AddTaskInput") {
                        InputField("title", at: \.title)
                        InputField("due", at: \.due)
                    }
                }
                .addQuery {
                    Field("tasks", at: Resolver.tasks)
                }
                .addMutation {
                    Field("addTask", at: Resolver.addTask) {
                        Argument("input", at: \.input)
                    }
                }
                .build()
        }
    }

    /// The marks of the package: `addTask` runs an operation.
    private static let packageMarks = GraphQLFieldMarks(["Mutation.addTask": addMark])

    /// The marks that a host gives to a gate on the composed endpoint: `add` of the group `tasks` runs an operation.
    static let composedMarks = GraphQLFieldMarks(["Mutation.tasks": addMark, "TasksMutation.add": addMark])

    /// The mark of the mutation that adds a task.
    private static let addMark = GraphQLFieldMark(
        operations: [CompositionMarks.addNote], parentOnly: false, personOnly: false)

    /// The group `tasks`: `list` and `add`.
    ///
    /// - Parameters:
    ///   - probe: The probe of the case.
    ///   - givesExecutableSchema: `true` when the endpoint of the group gives the schema that runs its documents.
    /// - Returns: The group.
    /// - Throws: An error of the schema builder of the package.
    static func group(probe: CompositionProbe, givesExecutableSchema: Bool) throws -> GraphQLCatalogGroup {
        var endpoint = CompositionEndpoint(
            name: "tasks", engine: try Engine(resolver: Resolver(probe: probe)), probe: probe, transaction: nil,
            fieldMarks: packageMarks)
        endpoint.givesExecutableSchema = givesExecutableSchema
        let built = endpoint
        return GraphQLCatalogGroup(
            name: built.name, scope: built.scope, sdl: built.schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.list: "tasks"],
                mutation: [GraphQLCatalogGroup.Standard.add: "addTask"]),
            feeds: [:], fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: built.name),
            endpoint: { _ in built })
    }
}
