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

        let requests = recorder.requests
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
}
