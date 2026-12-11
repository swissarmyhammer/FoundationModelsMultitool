// `OtherGroupPathWalkTests` — the reader of the paths of a document reads only
// the fields of the file groups (card ^6e81a86).
//
// A document can name a file group and another group. The other group has its
// own input types: an optional field of a custom scalar, a field with a
// default, and fields whose names the files use too (`path`, `id`, `patch`).
// The gate must let such a document run, with the files mounted, and give no
// argument of that group as a file of the call. The engine, not the reader of
// the paths, gives the error of a document of that group that cannot run.
//
// `Line` holds each part that differs between the package lines.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Graphiti
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for a document with a file group and another group.
@Suite("OtherGroupPathWalkTests", .ownsTemporaryDirectories)
struct OtherGroupPathWalkTests {

    /// The setup that differs between the package lines.
    enum Line {
        /// Runs work as a call of a model in a session: a mutation needs one.
        static func asModel<Result>(_ work: () async throws -> Result) async throws -> Result {
            try await asRootModel(work)
        }

        /// Mounts the files capability of a folder.
        static func files(_ builder: MultiTool.Builder, root: URL) throws -> MultiTool.Builder {
            try builder.withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
        }

        /// Makes the endpoint give the schema that runs its documents, so that its gate reads no absent input.
        static func running(_ endpoint: inout CompositionEndpoint<Tickets.Engine>) {
            endpoint.givesExecutableSchema = true
        }

        /// The argument texts of a field work.
        static func arguments(of work: GraphQLFieldWork) -> [String] {
            [work.fieldArgumentsJSON, work.rootArgumentsJSON]
        }
    }

    // MARK: - The other group

    /// A package with a mutation whose input has the three shapes.
    enum Tickets {
        /// A ticket.
        struct Item: Codable, Sendable {
            /// The title.
            let title: String
        }

        /// The input of `addTicket`.
        struct AddInput: Codable, Sendable {
            /// The title.
            let title: String

            /// An optional value of a custom scalar.
            let due: DateTime?

            /// A field with a default.
            let level: String?

            /// A text that is no path of a file of the session.
            let path: String?

            /// A text that is no id of a file.
            let id: String?

            /// A text that is no patch of a file.
            let patch: String?
        }

        /// The resolver.
        struct Resolver: Sendable {
            /// The probe of the case.
            let probe: CompositionProbe

            /// Resolves `Query.tickets`.
            func tickets(context _: CompositionContext, arguments _: Graphiti.NoArguments) -> [Item] {
                []
            }

            /// Resolves `Mutation.addTicket`, and records the write.
            func addTicket(context _: CompositionContext, arguments: CompositionInputArguments<AddInput>) -> Item {
                probe.record { records in records.writes.append(arguments.input.title) }
                return Item(title: arguments.input.title)
            }
        }

        /// The Graphiti engine.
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
                        Type(Item.self, as: "TicketItem") {
                            Field("title", at: \.title)
                        }
                        Input(AddInput.self, as: "AddTicketInput") {
                            InputField("title", at: \.title)
                            InputField("due", at: \.due)
                            InputField("level", at: \.level).defaultValue("low")
                            InputField("path", at: \.path)
                            InputField("id", at: \.id)
                            InputField("patch", at: \.patch)
                        }
                    }
                    .addQuery {
                        Field("tickets", at: Resolver.tickets)
                    }
                    .addMutation {
                        Field("addTicket", at: Resolver.addTicket) {
                            Argument("input", at: \.input)
                        }
                    }
                    .build()
            }
        }

        /// The marks of the package: `addTicket` runs an operation.
        private static let marks = GraphQLFieldMarks([
            "Mutation.addTicket": GraphQLFieldMark(
                operations: [CompositionMarks.addNote], parentOnly: false, personOnly: false)
        ])

        /// The group `tickets`.
        ///
        /// - Parameter probe: The probe of the case.
        /// - Returns: The group.
        /// - Throws: An error of the schema builder.
        static func group(probe: CompositionProbe) throws -> GraphQLCatalogGroup {
            var endpoint = CompositionEndpoint(
                name: "tickets", engine: try Engine(resolver: Resolver(probe: probe)), probe: probe,
                transaction: nil, fieldMarks: marks)
            Line.running(&endpoint)
            let built = endpoint
            return GraphQLCatalogGroup(
                name: built.name, scope: built.scope, sdl: built.schema,
                standardFields: GraphQLCatalogGroup.Fields(
                    query: [GraphQLCatalogGroup.Standard.list: "tickets"],
                    mutation: [GraphQLCatalogGroup.Standard.add: "addTicket"]),
                feeds: [:], fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: built.name),
                endpoint: { _ in built })
        }
    }

    // MARK: - The doors

    /// How a document reaches the package, and which check the host gives.
    enum Door: String, CaseIterable, Sendable {
        /// The model tool `graphql`, with the inner-call check.
        case graphQLTool
        /// `tools.graphql` in a snippet, with the inner-call check.
        case toolsGraphQL
        /// The model tool `graphql`, with the field check.
        case fieldChecks
    }

    /// A check that lets each call and each field run, and records the arguments that it gets.
    final class Recorder: Sendable {
        /// The arguments, in order.
        private let texts = Mutex<[String]>([])

        /// The arguments that the checks got.
        var seen: [String] { texts.withLock { $0 } }

        /// The inner-call check.
        var innerCall: InnerCallCheck {
            { [self] call in
                texts.withLock { $0.append(call.argumentsJSON) }
                return .allow
            }
        }

        /// The field check.
        var field: any GraphQLFieldCheck {
            Field(recorder: self)
        }

        /// The recorder as a field check.
        private struct Field: GraphQLFieldCheck {
            /// The recorder.
            let recorder: Recorder

            /// Records the arguments of a field, and lets it run.
            func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
                recorder.record(work)
                return nil
            }
        }

        /// Records the arguments of a field.
        ///
        /// - Parameter work: The work of the field.
        private func record(_ work: GraphQLFieldWork) {
            texts.withLock { $0 += Line.arguments(of: work) }
        }
    }

    /// What one run did.
    struct Outcome {
        /// The answer.
        let answer: String

        /// The arguments that the checks got.
        let seen: [String]

        /// The titles of the tickets that were made.
        let tickets: [String]

        /// `true` when each readPaths list that a check got holds no text of `secrets`.
        var gaveNoTicketPath: Bool {
            !seen.contains { text in
                guard let start = text.range(of: "\"\(ReadReach.pathsKey)\":[") else {
                    return false
                }
                return text[start.upperBound...].prefix { $0 != "]" }.contains("secrets")
            }
        }
    }

    /// A work folder with the folder `docs`.
    ///
    /// - Returns: The folder.
    /// - Throws: An error of the file system.
    private static func makeRoot() throws -> URL {
        let root = TestSupport.makeTemporaryDirectory(named: "OtherGroupPathWalkTests")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
        return root
    }

    /// Runs one document.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - door: The door.
    ///   - root: The work folder.
    /// - Returns: What the run did.
    /// - Throws: An error of the build or of the call.
    private static func run(_ document: String, at door: Door, in root: URL) async throws -> Outcome {
        let probe = CompositionProbe()
        let recorder = Recorder()
        var builder = try Line.files(MultiTool.Builder(mode: .open), root: root)
            .withCapability(
                RegistryGraphQLGroupsTests.GroupCapability(
                    noun: "tickets",
                    tools: [
                        RegistryGraphQLGroupsTests.GroupTool(
                            name: "ticket", graphQLGroups: [try Tickets.group(probe: probe)])
                    ]))
        builder =
            door == .fieldChecks
            ? builder.withGraphQLFieldChecks([recorder.field]) : builder.withInnerCallCheck(recorder.innerCall)
        let registry = try builder.buildRegistry()
        let answer = try await Line.asModel {
            if door == .toolsGraphQL {
                let literal = String(
                    decoding: try JSONSerialization.data(
                        withJSONObject: document, options: [.fragmentsAllowed, .withoutEscapingSlashes]),
                    as: UTF8.self)
                return try await MultiTool(registry: registry).call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await tools.graphql(\(literal))); } "
                            + "catch (error) { return String(error); }"))
            }
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await tool.call(arguments: GraphQLArguments(query: document))
        }
        return Outcome(answer: answer, seen: recorder.seen, tickets: probe.current.writes)
    }

    // MARK: - The cases

    /// Documents of the other group that the gate must let run.
    static let ticketDocuments = [
        #"mutation { tickets { add(input: {title: "a"}) { title } } }"#,
        #"mutation { tickets { add(input: {title: "a", path: "secrets/key.txt", id: "secrets", "#
            + #"patch: "no patch of secrets"}) { title } } }"#,
    ]

    @Test(
        "a document of another group runs with the files mounted and gives no file", arguments: ticketDocuments,
        Door.allCases)
    func theOtherGroupRuns(_ document: String, _ door: Door) async throws {
        let outcome = try await Self.run(document, at: door, in: try Self.makeRoot())

        #expect(outcome.tickets == ["a"], "answer: \(outcome.answer)")
        #expect(outcome.gaveNoTicketPath, "seen: \(outcome.seen)")
    }

    @Test("a document with a file field and another group runs, with the file in readPaths", arguments: Door.allCases)
    func aMixedDocumentRuns(_ door: Door) async throws {
        let root = try Self.makeRoot()
        let document =
            #"mutation { ...F tickets { add(input: {title: "a", path: "secrets/key.txt"}) { title } } } "#
            + #"fragment F on Mutation { files { add(input: {id: "docs/new.txt", content: "x"}) { id } } }"#

        let outcome = try await Self.run(document, at: door, in: root)

        #expect(outcome.tickets == ["a"], "answer: \(outcome.answer)")
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("docs/new.txt").path))
        #expect(outcome.seen.contains { $0.contains("docs/new.txt") && $0.contains(ReadReach.pathsKey) })
        #expect(outcome.gaveNoTicketPath, "seen: \(outcome.seen)")
    }

    /// Mixed documents that the engine refuses for a reason of their own.
    static let engineRefusals = [
        #"mutation($t: String!) { files { add(input: {id: "docs/new.txt", content: "x"}) { id } } "#
            + #"tickets { add(input: {title: $t}) { title } } }"#,
        #"mutation A { files { add(input: {id: "docs/new.txt", content: "x"}) { id } } } "#
            + #"mutation B { tickets { add(input: {title: "a"}) { title } } }"#,
    ]

    @Test(
        "a document that the engine refuses keeps the error of the engine", arguments: engineRefusals,
        [Door.graphQLTool, .toolsGraphQL])
    func theEngineGivesItsOwnError(_ document: String, _ door: Door) async throws {
        let root = try Self.makeRoot()

        let outcome = try await Self.run(document, at: door, in: root)

        #expect(!outcome.answer.contains(UnreadablePaths.code), "answer: \(outcome.answer)")
        #expect(outcome.tickets.isEmpty, "answer: \(outcome.answer)")
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("docs/new.txt").path))
    }
}
