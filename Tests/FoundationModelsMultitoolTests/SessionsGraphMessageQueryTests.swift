// `SessionsGraphMessageQueryTests` — the behavioral suite of the
// `Query.message` field of the `sessions` GraphQL endpoint: one message to a
// session, read or not read, found by its id. The field marks nothing.
//
// Each case uses its own `InMemorySessionDirectory`. No case waits.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `Query.message` of the `sessions` endpoint.
@Suite("SessionsGraphMessageQueryTests", .ownsTemporaryDirectories)
struct SessionsGraphMessageQueryTests {

    // MARK: - Constants

    /// The shared fixtures of the sessions tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The name of the field.
    private static let field = "message"

    /// The device of the user that sends each message.
    private static let deviceViewer = GraphQLViewer(clientId: Fixtures.userClientID, trust: .userDevice)

    /// A second device of the user.
    private static let otherDeviceViewer = GraphQLViewer(clientId: "client-other-device", trust: .userDevice)

    /// The count of the messages that each case sends.
    private static let sentCount = 2

    // MARK: - Helpers

    /// Reads one message on the endpoint of `directory`.
    ///
    /// - Parameters:
    ///   - id: The id of the message.
    ///   - session: The session that got it.
    ///   - viewer: The viewer.
    ///   - directory: The directory.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws.
    private static func show(
        _ id: MailID, in session: ULID, viewer: GraphQLViewer, directory: InMemorySessionDirectory
    ) async throws -> GraphQLReply {
        try await GraphQLReply.run(
            "{ \(field)(id: \"\(id)\", sessionId: \"\(session.ulidString)\") { id text isRead } }",
            viewer: viewer, on: SessionsGraph.endpoint(of: directory))
    }

    /// Registers a session and sends ``sentCount`` messages of the user to
    /// it.
    ///
    /// - Parameter directory: The directory.
    /// - Returns: The session and the ids of the messages.
    /// - Throws: What the directory throws.
    private static func sessionWithMessages(
        in directory: InMemorySessionDirectory
    ) async throws -> (session: ULID, sent: [MailID]) {
        let target = Fixtures.summary()
        directory.register(target)
        return (target.id, try await Fixtures.sendUserMessages(sentCount, to: target.id, in: directory))
    }

    // MARK: - The message

    @Test("message gives the message with its text, and an unread message has isRead false")
    func itGivesTheMessage() async throws {
        let directory = InMemorySessionDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        let id = try #require(sent.first)

        let reply = try await Self.show(id, in: session, viewer: Self.deviceViewer, directory: directory)

        let message = try reply.object(Self.field)
        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(message["id"] as? String == id.description)
        #expect(message["text"] as? String == Fixtures.userMessageText)
        #expect(message["isRead"] as? Bool == false)
    }

    @Test("message marks nothing read")
    func itMarksNothing() async throws {
        let directory = InMemorySessionDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)

        _ = try await Self.show(try #require(sent.first), in: session, viewer: Self.deviceViewer, directory: directory)

        #expect(try await Fixtures.unreadIDs(to: session, in: directory) == sent)
    }

    @Test("a message that one device marked read has isRead true on another device: one state for the account")
    func aReadMarkIsReadOnEachDevice() async throws {
        let directory = InMemorySessionDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)
        let id = try #require(sent.first)
        _ = try await GraphQLReply.run(
            "mutation { updateMessage(input: {id: \"\(id)\", sessionId: \"\(session.ulidString)\", read: true}) { id } }",
            viewer: Self.deviceViewer, on: SessionsGraph.endpoint(of: directory))

        let reply = try await Self.show(id, in: session, viewer: Self.otherDeviceViewer, directory: directory)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(try reply.object(Self.field)["isRead"] as? Bool == true)
    }

    // MARK: - The null answers

    @Test("message with an id that no message to the session has is null")
    func anUnknownIDIsNull() async throws {
        let directory = InMemorySessionDirectory()
        let (session, _) = try await Self.sessionWithMessages(in: directory)

        let reply = try await Self.show(MailID(ULID()), in: session, viewer: Self.deviceViewer, directory: directory)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(reply.isNull(Self.field))
    }

    @Test("message of a session that the viewer cannot see is null")
    func aHiddenSessionIsNull() async throws {
        let directory = InMemorySessionDirectory()
        let (session, sent) = try await Self.sessionWithMessages(in: directory)

        let reply = try await Self.show(
            try #require(sent.first), in: session, viewer: GraphQLViewer.external(owning: []), directory: directory)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(reply.isNull(Self.field))
    }
}
