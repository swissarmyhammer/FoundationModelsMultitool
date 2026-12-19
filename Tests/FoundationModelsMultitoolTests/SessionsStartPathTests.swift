import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the one start path of a session of an agent: `add session`
/// and a send to `@<agent>` both start the session through
/// ``SessionsToolContext/start(with:by:)``, so both give the directory the
/// same ``SessionStartRequest`` for the same agent, folder and message.
@Suite("SessionsStartPathTests", .ownsTemporaryDirectories)
struct SessionsStartPathTests {
    // MARK: - Shared test constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The agent of each start.
    private static let reviewerAgent = "Reviewer"

    /// The first message of each start.
    private static let messageText = "Please review the parser."

    /// The client of each start by a user.
    private static let clientID = "client-test"

    /// The user that starts a session in the cases of a user send.
    private static let user = SessionMessageSender.user(clientID: clientID)

    /// The deepest session of a tree in the cases of the nesting bound: only
    /// a root session, so each start by a session is past the bound.
    private static let rootOnlyDepth = 1

    // MARK: - Helpers

    /// A directory that forwards to a directory with a launcher of
    /// ``reviewerAgent``, and records each start request.
    ///
    /// - Returns: The backing directory, the forwarding directory and the
    ///   recorder.
    private static func recordingDirectory() -> (
        backing: InMemorySessionDirectory, directory: ForwardingSessionDirectory,
        requests: SessionDirectoryStartRequests
    ) {
        let backing = Fixtures.directoryWithLauncher(agentIDs: [reviewerAgent])
        let requests = SessionDirectoryStartRequests()
        return (backing, ForwardingSessionDirectory(backing: backing, startRequests: requests), requests)
    }

    // MARK: - One start path

    @Test("send message to @agent and add session give the directory the same start request")
    func aSendToAnAgentAndAnAddSessionGiveTheSameRequest() async throws {
        let (backing, directory, recorder) = Self.recordingDirectory()
        let tool = try SessionsTool(directory: directory)

        try await Fixtures.asCaller(in: backing) { _ in
            _ = try await tool.run(
                Fixtures.payload("send message", [("to", "@\(Self.reviewerAgent)"), ("message", Self.messageText)]))
            _ = try await tool.run(
                Fixtures.payload(
                    "add session",
                    [
                        ("agent", Self.reviewerAgent), ("folder", Fixtures.workingFolder.path),
                        ("message", Self.messageText),
                    ]))
        }

        let requests = recorder.values
        try #require(requests.count == 2)
        #expect(requests[0] == requests[1])
    }

    @Test("a send to an agent address gives a started receipt for the new session")
    func aSendToAnAgentGivesAStartedReceipt() async throws {
        let (backing, directory, _) = Self.recordingDirectory()
        let context = SessionsToolContext(directory: directory)
        let caller = Fixtures.summary()
        backing.register(caller)

        let receipts = try await context.send(
            text: Self.messageText, to: .agent(id: Self.reviewerAgent, folder: nil), from: .session(caller.id))

        let started = try #require(
            try await backing.sessions(matching: SessionQuery(parent: .session(caller.id))).first)
        #expect(receipts == [SessionSendReceipt(target: started.id, outcome: .started)])
    }

    // MARK: - Facts of the first message

    @Test("a user send to @agent with a source session gives the start request that source")
    func aUserSendCarriesTheSourceSession() async throws {
        let (_, directory, recorder) = Self.recordingDirectory()
        let source = ULID()

        _ = try await SessionsToolContext(directory: directory).send(
            text: Self.messageText, to: .agent(id: Self.reviewerAgent, folder: nil), from: Self.user,
            sourceSession: source)

        #expect(recorder.values.map(\.source) == [.session(source)])
    }

    @Test("a user send to @agent in reply to a message gives the start request that reply")
    func aUserSendCarriesTheReply() async throws {
        let (_, directory, recorder) = Self.recordingDirectory()
        let original = MailID()

        _ = try await SessionsToolContext(directory: directory).send(
            text: Self.messageText, to: .agent(id: Self.reviewerAgent, folder: nil), inReplyTo: original,
            from: Self.user)

        #expect(recorder.values.map(\.reply) == [.inReplyTo(original)])
    }

    @Test("a user send to @agent gives a started receipt with the id of the first mail")
    func aUserSendGivesTheFirstMailID() async throws {
        let (backing, directory, _) = Self.recordingDirectory()

        let receipts = try await SessionsToolContext(directory: directory).send(
            text: Self.messageText, to: .agent(id: Self.reviewerAgent, folder: nil), from: Self.user)

        let started = try #require(receipts.first?.target)
        let firstMail = try await backing.messages(of: started, after: nil, first: receipts.count + 1)
        #expect(receipts.map(\.messageID) == firstMail.messages.map(\.id))
    }

    // MARK: - Nesting bound

    @Test("send message to @agent past the nesting bound gives the corrective of the refusal")
    func aSendPastTheNestingBoundIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher(
            agentIDs: [Self.reviewerAgent], maxSubagentDepth: Self.rootOnlyDepth)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await tool.run(
                Fixtures.payload("send message", [("to", "@\(Self.reviewerAgent)"), ("message", Self.messageText)]))
        }

        let refusal = SessionDirectoryError.startRefused(
            reason: SessionNesting.tooDeepReason(maxDepth: Self.rootOnlyDepth))
        #expect(output == SessionsToolText.corrective(for: refusal as any Error))
    }
}
