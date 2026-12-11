// `AmbiguousReferenceRuleTests` — the answer of a reference that names more
// than one session gives no data of a session that a rule protects (card
// ^xybq31d).
//
// The answer always gives the number of the matches and the id of each one, so
// that the caller can correct the call. It gives the title and the folder of a
// match only when the caller can run `show session` of that match.
//
// Each case uses `PersonRule`, as the rule gate of a host selects a call, on
// each door: the tool, a snippet, and the model tool `graphql`.

import Foundation
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the answer of an ambiguous reference under a rule.
@Suite("AmbiguousReferenceRuleTests", .ownsTemporaryDirectories)
struct AmbiguousReferenceRuleTests {
    /// The title of each of the two sessions.
    private static let title = "Heliotrope plan"

    /// The reference that names the two sessions.
    private static let reference = "@heliotrope-plan"

    /// The title that no change of a case gives.
    private static let newTitle = "New plan"

    /// The words of the count of the matches.
    private static let countWords = "2 sessions"

    /// The rule that denies `show session`.
    private static let showRule = PersonRule(commands: ["show session"])

    /// The two sessions of one case, which the reference names.
    struct World: Sendable {
        /// The directory of the sessions.
        let directory: InMemorySessionDirectory

        /// The `sessions` tool.
        let tool: SessionsTool

        /// The first session.
        let first: SessionSummary

        /// The second session, in another folder.
        let second: SessionSummary

        /// The titles of the two sessions now.
        ///
        /// - Returns: The titles.
        /// - Throws: A fault of the directory.
        func titles() async throws -> [String?] {
            try await [
                SessionsToolFixtures.summary(of: first.id, in: directory).title,
                SessionsToolFixtures.summary(of: second.id, in: directory).title,
            ]
        }
    }

    /// Runs work as a caller session with two sessions that have one title.
    ///
    /// - Parameter body: The work.
    /// - Returns: What the work gave.
    /// - Throws: A fault of the mount or of the work.
    private static func inWorld<Result>(_ body: (World) async throws -> Result) async throws -> Result {
        let folder = TestSupport.makeTemporaryDirectory(named: "AmbiguousReferenceRuleTests")
        let directory = InMemorySessionDirectory(now: { SessionsToolFixtures.fixedDate })
        let first = SessionsToolFixtures.summary(title: title, folder: URL(fileURLWithPath: "/work/first"))
        let second = SessionsToolFixtures.summary(title: title, folder: URL(fileURLWithPath: "/work/second"))
        directory.register(first)
        directory.register(second)
        return try await SessionsToolFixtures.asCaller(in: directory, folder: folder) { _ in
            let tool = try SessionsTool(directory: directory, searcher: RecordingQuerySearcher())
            return try await body(World(directory: directory, tool: tool, first: first, second: second))
        }
    }

    /// A message to the session that the reference names. `send message` is an
    /// operation of the tool and of code mode; `edit session` is in GraphQL
    /// only.
    private static let send = SessionsSecondDoorRuleTests.Call(
        op: "send message", verb: "sendMessage", arguments: ["to": reference, "message": "hi"])

    /// The documents whose reference names the two sessions.
    static let documents = [
        #"mutation { sessions { update(input: { id: "@heliotrope-plan", title: "New plan" }) { id } } }"#,
        #"mutation { sessions { trash(input: { id: "@heliotrope-plan" }) { id } } }"#,
        #"{ sessions { search(query: "@heliotrope-plan") { total } } }"#,
        #"{ search(query: "@heliotrope-plan") { sections { error { code message } } } }"#,
    ]

    /// Calls the model tool `graphql` over the sessions.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - builder: The check of the host on the builder.
    ///   - world: The sessions.
    /// - Returns: The JSON text of the response.
    /// - Throws: A fault of the mount or of the call.
    private static func response(
        to document: String, checkedBy builder: (MultiTool.Builder) -> MultiTool.Builder, in world: World
    ) async throws -> String {
        let registry = try builder(MultiTool.Builder(mode: .open).withSessions(world.tool)).buildRegistry()
        let tool = try #require(
            try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
        return try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: document)) }
    }

    /// Expects an answer with the count and the two ids, and no title and no
    /// folder.
    ///
    /// - Parameters:
    ///   - answer: The answer.
    ///   - world: The sessions.
    private static func expectOnlyIDs(_ answer: String, of world: World) {
        #expect(answer.contains(countWords), "answer: \(answer)")
        for match in [world.first, world.second] {
            #expect(answer.contains(match.id.ulidString), "answer: \(answer)")
            #expect(!answer.contains(match.workingDirectory.lastPathComponent), "answer: \(answer)")
        }
        #expect(!answer.contains(title), "answer: \(answer)")
    }

    @Test(
        "with a show session rule, the tool gives the ids and the count only",
        arguments: SessionsSecondDoorRuleTests.Path.allCases)
    func theToolHidesTheTitles(_ path: SessionsSecondDoorRuleTests.Path) async throws {
        try await Self.inWorld { world in
            let answer = try await SessionsSecondDoorRuleTests.answer(
                to: Self.send, on: path, checkedBy: Self.showRule.check, of: world.tool)

            Self.expectOnlyIDs(answer, of: world)
            #expect(try await world.titles() == [Self.title, Self.title])
        }
    }

    @Test(
        "with a rule on another operation, the tool gives each title",
        arguments: SessionsSecondDoorRuleTests.Path.allCases)
    func theToolGivesTheTitles(_ path: SessionsSecondDoorRuleTests.Path) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["empty trash"])

            let answer = try await SessionsSecondDoorRuleTests.answer(
                to: Self.send, on: path, checkedBy: rule.check, of: world.tool)

            #expect(answer.contains(Self.countWords), "answer: \(answer)")
            #expect(answer.contains(Self.title), "answer: \(answer)")
        }
    }

    @Test("a show session rule of one match hides only the title and the folder of that match")
    func aRuleOfOneMatchHidesOnlyThatMatch() async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["show session"], sessions: [world.first.id.ulidString])

            let answer = try await SessionsSecondDoorRuleTests.answer(
                to: Self.send, on: .direct, checkedBy: rule.check, of: world.tool)

            #expect(!answer.contains(world.first.workingDirectory.path), "answer: \(answer)")
            #expect(answer.contains(world.second.workingDirectory.path), "answer: \(answer)")
        }
    }

    @Test("with a show session rule, graphql gives the ids and the count only", arguments: documents)
    func graphQLHidesTheTitles(_ document: String) async throws {
        try await Self.inWorld { world in
            let json = try await Self.response(
                to: document, checkedBy: { $0.withGraphQLFieldChecks([Self.showRule.fieldCheck]) }, in: world)

            #expect(json.contains("AMBIGUOUS_REFERENCE"), "response: \(json)")
            Self.expectOnlyIDs(json, of: world)
            #expect(try await world.titles() == [Self.title, Self.title])
        }
    }

    @Test("with a rule on another operation, graphql gives each title", arguments: documents)
    func graphQLGivesTheTitles(_ document: String) async throws {
        try await Self.inWorld { world in
            let rule = PersonRule(commands: ["empty trash"])

            let json = try await Self.response(
                to: document, checkedBy: { $0.withGraphQLFieldChecks([rule.fieldCheck]) }, in: world)

            #expect(json.contains(Self.title), "response: \(json)")
        }
    }

    @Test("a host that runs the composed schema with its gate gets the ids and the count only", arguments: documents)
    func theComposedSchemaHidesTheTitles(_ document: String) async throws {
        try await Self.inWorld { world in
            let schema = try ComposedGraphQLSchema(
                groups: [SessionsGraph.endpoint(of: world.directory).catalogGroup])
            let gate = ComposedGraphQLGate(
                checks: [Self.showRule.fieldCheck], isChildRun: false, sessionGroups: nil, folderCheck: nil)

            let json = try await asRootModel {
                try await schema.execute(query: document, viewer: nil, session: nil, gate: gate)
            }

            #expect(json.contains("AMBIGUOUS_REFERENCE"), "response: \(json)")
            Self.expectOnlyIDs(json, of: world)
        }
    }

    /// A field check that allows each field, and counts the questions about
    /// `show session`.
    private final class ShowCounter: GraphQLFieldCheck {
        /// The number of the questions.
        private let count = Mutex(0)

        /// The number of the questions until now.
        var questions: Int { count.withLock { $0 } }

        /// Counts a question about `show session`, and allows the field.
        ///
        /// - Parameter work: The field.
        /// - Returns: `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            if work.operation.op == "show session" {
                count.withLock { $0 += 1 }
            }
            return nil
        }
    }

    @Test("the root search asks each check about each match one time")
    func theRootSearchAsksOneTime() async throws {
        try await Self.inWorld { world in
            let counter = ShowCounter()

            _ = try await Self.response(
                to: #"{ search(query: "@heliotrope-plan") { sections { error { code } } } }"#,
                checkedBy: { $0.withGraphQLFieldChecks([counter]) }, in: world)

            #expect(counter.questions == [world.first, world.second].count)
        }
    }

    @Test("graphql with only the check of the calls hides the titles that its show session rule protects")
    func graphQLAsksTheCheckOfTheCalls() async throws {
        try await Self.inWorld { world in
            let json = try await Self.response(
                to: Self.documents[0], checkedBy: { $0.withInnerCallCheck(Self.showRule.check) }, in: world)

            Self.expectOnlyIDs(json, of: world)
        }
    }
}
