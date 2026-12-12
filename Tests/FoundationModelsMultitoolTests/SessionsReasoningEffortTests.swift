// `SessionsReasoningEffortTests` — the `reasoningEffort` field of a session and the `reasoningEffort`
// field of `edit session`, in the `sessions` tool and in the `sessions` GraphQL endpoint (task `^mnrxp2k`).
//
// The host owns the value: a case gives the endpoint a fake ``SessionReasoningEffortHost``, reads the
// value through the field, and changes it through the edit. Each case has its own
// `InMemorySessionDirectory`. No case waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the field `reasoningEffort` of a session and for the edit of it through the one
/// host seam, in the tool and in the endpoint.
@Suite("SessionsReasoningEffortTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct SessionsReasoningEffortTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The suite of the change feed, whose subscription helper the change case uses.
    private typealias Changes = SessionsGraphChangesTests

    /// The client of the cases.
    private static let clientViewer = GraphQLViewer.testClient

    /// The effort that a case gives to an edit. The fake host stores it in lower case.
    private static let givenEffort = " HIGH "

    /// The value that the fake host stores for ``givenEffort``.
    private static let storedEffort = "high"

    /// The text of the failure of a fake host.
    private static let failureText = "the model has no such effort"

    /// The `session` query of one id, with the field.
    private static let readQuery = "query($id: ID!) { session(id: $id) { reasoningEffort } }"

    /// The `updateSession` mutation of one id, with the effort as a variable.
    private static let setMutation = """
        mutation($id: ID!, $effort: String) { updateSession(input: {id: $id, reasoningEffort: $effort}) \
        { id reasoningEffort } }
        """

    /// The `updateSession` mutation of one id, with a null effort and a title.
    private static let nullMutation = """
        mutation($id: ID!) { updateSession(input: {id: $id, reasoningEffort: null, title: "Other"}) \
        { id reasoningEffort } }
        """

    /// The `updateSession` mutation of one id, with only a title.
    private static let titleMutation = """
        mutation($id: ID!) { updateSession(input: {id: $id, title: "Other"}) { id reasoningEffort } }
        """

    // MARK: - Helpers

    /// Two sessions in their own directory, a fake host, and the endpoint of that directory with the host.
    private struct Setup {
        /// The directory that holds the sessions.
        let directory = Fixtures.directoryWithLauncher()

        /// The session of the case.
        let session = Fixtures.summary()

        /// A second session, whose change marks the end of the changes of a case.
        let marker = Fixtures.summary()

        /// The fake host of the endpoint.
        let host: RecordingReasoningEffortHost

        /// The endpoint over ``directory``. The setup holds it, because the endpoint cache holds an
        /// endpoint weakly.
        let graph: SessionsGraph

        /// Registers the sessions and gives the host to the endpoint.
        ///
        /// - Parameter host: The host. The default is a host with no effort.
        init(host: RecordingReasoningEffortHost = RecordingReasoningEffortHost()) {
            directory.register(session)
            directory.register(marker)
            self.host = host
            graph = SessionsGraph.endpoint(of: directory, reasoningEffortHost: host)
        }

        /// Runs one document on ``graph``, with the id of ``session`` and an effort.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - effort: The value of the variable `effort`, or `nil` for none.
        /// - Returns: The response.
        /// - Throws: What the endpoint throws.
        func run(_ document: String, effort: String? = nil) async throws -> GraphQLReply {
            var variables: [String: Map] = ["id": .string(session.id.ulidString)]
            if let effort {
                variables["effort"] = .string(effort)
            }
            return try await GraphQLReply.run(document, variables: variables, viewer: clientViewer, on: graph)
        }

        /// A marker action: gives ``marker`` a new title, which changes it once.
        ///
        /// - Throws: What the directory throws.
        func mark() async throws {
            _ = try await directory.setTitle("Marker", of: marker.id)
        }
    }

    /// The effort that a response gives at the field `reasoningEffort` of the object at `key`.
    ///
    /// - Parameters:
    ///   - reply: The response.
    ///   - key: The key of the object in `data`.
    /// - Returns: The text, or `nil` for a null.
    /// - Throws: An error when `data` has no object at `key`.
    private static func effort(in reply: GraphQLReply, at key: String) throws -> String? {
        try reply.object(key)["reasoningEffort"] as? String
    }

    /// Runs one call of the tool as the caller session.
    ///
    /// - Parameters:
    ///   - directory: The directory of the tool.
    ///   - host: The host of the tool, or `nil` for none.
    ///   - op: The op string.
    ///   - fields: The fields of the call.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func callTool(
        in directory: InMemorySessionDirectory, host: RecordingReasoningEffortHost?, _ op: String,
        _ fields: [(String, any ConvertibleToGeneratedContent)]
    ) async throws -> String {
        let tool = try SessionsTool(directory: directory, reasoningEffortHost: host)
        return try await Fixtures.asCaller(in: directory) { _ in
            try await tool.run(Fixtures.payload(op, fields))
        }
    }

    // MARK: - The field

    @Test("the field gives the live effort of each session: two sessions, two values")
    func theFieldGivesTheEffortOfEachSession() async throws {
        let setup = Setup()
        let first = setup.session.id
        let second = setup.marker.id
        let host = RecordingReasoningEffortHost(efforts: [first: "low", second: "xhigh"])
        let graph = SessionsGraph.endpoint(of: setup.directory, reasoningEffortHost: host)

        let firstReply = try await GraphQLReply.run(
            Self.readQuery, variables: ["id": .string(first.ulidString)], viewer: Self.clientViewer, on: graph)
        let secondReply = try await GraphQLReply.run(
            Self.readQuery, variables: ["id": .string(second.ulidString)], viewer: Self.clientViewer, on: graph)

        #expect(try Self.effort(in: firstReply, at: "session") == "low", "errors: \(firstReply.messages)")
        #expect(try Self.effort(in: secondReply, at: "session") == "xhigh", "errors: \(secondReply.messages)")
    }

    @Test("the field gives the new value after the host changes it, and stores no copy")
    func theFieldIsNotACopy() async throws {
        let setup = Setup()

        let before = try await setup.run(Self.readQuery)
        _ = try await setup.host.setReasoningEffort("medium", of: setup.session.id)
        let after = try await setup.run(Self.readQuery)

        #expect(try Self.effort(in: before, at: "session") == nil)
        #expect(try Self.effort(in: after, at: "session") == "medium")
    }

    @Test("the field is null when the host gives no effort seam")
    func theFieldIsNullWithNoSeam() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let session = Fixtures.summary()
        directory.register(session)

        let reply = try await GraphQLReply.run(
            Self.readQuery, variables: ["id": .string(session.id.ulidString)], viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(try reply.object("session")["reasoningEffort"] is NSNull)
    }

    @Test("a failed read of the host gives REASONING_EFFORT_FAILED with the text of the failure")
    func aFailedReadGivesTheCode() async throws {
        let failure = ReasoningEffortHostFailure(description: Self.failureText)
        let setup = Setup(host: RecordingReasoningEffortHost(readFailure: failure))

        let reply = try await setup.run(Self.readQuery)

        #expect(reply.codes == ["REASONING_EFFORT_FAILED"])
        #expect(reply.messages.first?.contains(Self.failureText) == true, "messages: \(reply.messages)")
    }

    // MARK: - updateSession

    @Test("updateSession sets the effort through the host and gives the value that the host stored")
    func updateSessionSetsTheEffort() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.setMutation, effort: Self.givenEffort)

        #expect(await setup.host.setCalls == [ReasoningEffortSetCall(session: setup.session.id, effort: Self.givenEffort)])
        #expect(try Self.effort(in: reply, at: "updateSession") == Self.storedEffort, "errors: \(reply.messages)")
    }

    @Test("updateSession with no reasoningEffort leaves the effort, and calls no set")
    func updateSessionWithNoEffortLeavesIt() async throws {
        let setup = Setup()
        _ = try await setup.host.setReasoningEffort("low", of: setup.session.id)

        let reply = try await setup.run(Self.titleMutation)

        #expect(await setup.host.setCalls.count == 1)
        #expect(try Self.effort(in: reply, at: "updateSession") == "low", "errors: \(reply.messages)")
    }

    @Test("updateSession with a null reasoningEffort leaves the effort, and calls no set")
    func updateSessionWithANullEffortLeavesIt() async throws {
        let setup = Setup()
        _ = try await setup.host.setReasoningEffort("low", of: setup.session.id)

        let reply = try await setup.run(Self.nullMutation)

        #expect(await setup.host.setCalls.count == 1)
        #expect(try Self.effort(in: reply, at: "updateSession") == "low", "errors: \(reply.messages)")
    }

    @Test("updateSession with a refusal of the host gives REASONING_EFFORT_FAILED and changes nothing")
    func updateSessionWithARefusalGivesTheCode() async throws {
        let failure = ReasoningEffortHostFailure(description: Self.failureText)
        let setup = Setup(host: RecordingReasoningEffortHost(setFailure: failure))

        let reply = try await setup.run(
            "mutation($id: ID!) { updateSession(input: {id: $id, title: \"Other\", reasoningEffort: \"bogus\"}) { id } }")

        let title = try await Fixtures.summary(of: setup.session.id, in: setup.directory).title
        #expect(reply.codes == ["REASONING_EFFORT_FAILED"])
        #expect(reply.messages.first?.contains(Self.failureText) == true, "messages: \(reply.messages)")
        #expect(title == nil)
    }

    @Test("updateSession with an effort and no host gives REASONING_EFFORT_UNAVAILABLE")
    func updateSessionWithNoHostGivesTheCode() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let session = Fixtures.summary()
        directory.register(session)

        let reply = try await GraphQLReply.run(
            "mutation($id: ID!) { updateSession(input: {id: $id, reasoningEffort: \"high\"}) { id } }",
            variables: ["id": .string(session.id.ulidString)], viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))

        #expect(reply.codes == ["REASONING_EFFORT_UNAVAILABLE"])
    }

    @Test("updateSession with only a reasoningEffort is a change, and gives one changed entry")
    func updateSessionOfTheEffortGivesOneChangedEntry() async throws {
        let setup = Setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph, viewer: Self.clientViewer)
        var subscription = try await Changes.subscribe(to: setup.graph, after: cursor, viewer: Self.clientViewer)

        let reply = try await setup.run(Self.setMutation, effort: Self.givenEffort)
        try await setup.mark()
        let changes = [try await subscription.nextChange(), try await subscription.nextChange()]

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(changes.map(\.changed) == [[setup.session.id.ulidString], [setup.marker.id.ulidString]])
    }

    // MARK: - edit session

    @Test("edit session sets the effort through the host, and the answer gives the stored value")
    func editSessionSetsTheEffort() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)
        let host = RecordingReasoningEffortHost()

        let answer = try await Self.callTool(
            in: directory, host: host, "edit session",
            [("id", other.id.ulidString), ("reasoningEffort", Self.givenEffort)])

        #expect(await host.setCalls == [ReasoningEffortSetCall(session: other.id, effort: Self.givenEffort)])
        #expect(answer.contains("reasoning effort \(Self.storedEffort)"), "answer: \(answer)")
    }

    @Test("edit session with no reasoningEffort leaves the effort, and calls no set")
    func editSessionWithNoEffortLeavesIt() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)
        let host = RecordingReasoningEffortHost(efforts: [other.id: "low"])

        _ = try await Self.callTool(
            in: directory, host: host, "edit session", [("id", other.id.ulidString), ("title", "Other")])

        #expect(await host.setCalls.isEmpty)
        #expect(try await host.reasoningEffort(of: other.id) == "low")
    }

    @Test("edit session with a refusal of the host answers the failure, and changes nothing")
    func editSessionWithARefusalAnswersTheFailure() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)
        let host = RecordingReasoningEffortHost(setFailure: ReasoningEffortHostFailure(description: Self.failureText))

        let answer = try await Self.callTool(
            in: directory, host: host, "edit session",
            [("id", other.id.ulidString), ("title", "Other"), ("reasoningEffort", "bogus")])

        #expect(answer.contains(Self.failureText), "answer: \(answer)")
        #expect(try await Fixtures.summary(of: other.id, in: directory).title == nil)
    }

    @Test("edit session with an effort and no host answers that the server cannot set it")
    func editSessionWithNoHostAnswersTheCorrective() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)

        let answer = try await Self.callTool(
            in: directory, host: nil, "edit session", [("id", other.id.ulidString), ("reasoningEffort", "high")])

        #expect(answer == SessionsToolText.noReasoningEffortHost, "answer: \(answer)")
    }

    // MARK: - show session

    @Test("show session gives the live effort of the session")
    func showSessionGivesTheEffort() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)
        let host = RecordingReasoningEffortHost(efforts: [other.id: "xhigh"])

        let answer = try await Self.callTool(in: directory, host: host, "show session", [("id", other.id.ulidString)])

        #expect(answer.contains("Reasoning effort: xhigh"), "answer: \(answer)")
    }

    @Test("show session gives no line of the effort when the host gives no seam")
    func showSessionWithNoHostGivesNoLine() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let other = Fixtures.summary()
        directory.register(other)

        let answer = try await Self.callTool(in: directory, host: nil, "show session", [("id", other.id.ulidString)])

        #expect(!answer.contains("Reasoning effort"), "answer: \(answer)")
    }
}
