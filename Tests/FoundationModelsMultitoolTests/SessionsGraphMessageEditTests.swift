// `SessionsGraphMessageEditTests` — the behavioral suite of the
// `updateMessage` mutation of the `sessions` GraphQL endpoint: the mark of
// some messages read, with the rules of `edit message` of the tool.
//
// Each case uses its own `InMemorySessionDirectory`, and reads the inbox in
// the directory after the call. No case waits.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `Mutation.updateMessage` of the `sessions` endpoint.
@Suite("SessionsGraphMessageEditTests", .ownsTemporaryDirectories)
struct SessionsGraphMessageEditTests {

    // MARK: - Constants

    /// The shared fixtures of the sessions tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The name of the mutation.
    private static let mutation = "updateMessage"

    /// A device of the user: the client of the user that sends each message.
    private static let deviceViewer = GraphQLViewer(clientId: Fixtures.userClientID, trust: .userDevice)

    /// The client id of a second device of the user.
    private static let otherClientID = "client-other-device"

    /// The count of the messages that each case sends.
    private static let sentCount = 3

    /// The index of the message that a case marks: the middle message.
    private static let markedIndex = 1

    /// The code of an argument that is not valid.
    private static let invalidCode = "INVALID_SESSION"

    /// The code of a message or a session that the caller cannot use.
    private static let notFoundCode = "NOT_FOUND"

    /// The code of a mutation that an external client cannot make.
    private static let externalCode = "EXTERNAL_CLIENT_READ_ONLY"

    // MARK: - Helpers

    /// Runs one mark of a message on the endpoint of `directory`.
    ///
    /// - Parameters:
    ///   - field: The name of the root field: the mutation or an alias.
    ///   - input: The fields of the input object, in GraphQL.
    ///   - viewer: The viewer, or `nil` for a call of the agent.
    ///   - directory: The directory.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws.
    private static func mark(
        field: String = mutation, _ input: String, viewer: GraphQLViewer? = nil,
        in directory: InMemorySessionDirectory
    ) async throws -> GraphQLReply {
        try await GraphQLReply.run(
            "mutation { \(field)(input: {\(input)}) { id isRead } }", viewer: viewer,
            on: SessionsGraph.endpoint(of: directory))
    }

    /// The input of a mark.
    ///
    /// - Parameters:
    ///   - id: The message.
    ///   - session: The session that got it.
    ///   - read: The value of `read`.
    ///   - upTo: True to add `upTo: true`.
    /// - Returns: The fields of the input object.
    private static func input(of id: MailID, in session: ULID, read: Bool = true, upTo: Bool = false) -> String {
        let mark = "id: \"\(id)\", sessionId: \"\(session.ulidString)\", read: \(read)"
        return upTo ? "\(mark), upTo: true" : mark
    }

    // MARK: - The marks

    @Test("updateMessage of the agent marks its message read, and gives it with isRead true")
    func theAgentMarksItsMessage() async throws {
        let directory = InMemorySessionDirectory()

        let (sent, reply, unread) = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            let reply = try await Self.mark(Self.input(of: sent[Self.markedIndex], in: callerID), in: directory)
            return (sent, reply, try await Fixtures.unreadIDs(to: callerID, in: directory))
        }

        let marked = try reply.list(Self.mutation)
        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(marked.map { $0["id"] as? String } == [sent[Self.markedIndex].description])
        #expect(marked.map { $0["isRead"] as? Bool } == [true])
        #expect(unread == Array(sent[..<Self.markedIndex] + sent[(Self.markedIndex + 1)...]))
    }

    @Test("updateMessage with upTo from a device of the user marks each message up to the id")
    func aDeviceMarksUpToTheMessage() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary()
        directory.register(target)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: target.id, in: directory)

        let reply = try await Self.mark(
            Self.input(of: sent[Self.markedIndex], in: target.id, upTo: true), viewer: Self.deviceViewer,
            in: directory)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(
            try reply.list(Self.mutation).map { $0["id"] as? String }
                == sent.prefix(Self.markedIndex + 1).map { $0.description })
        let unread = try await Fixtures.unreadIDs(to: target.id, in: directory)
        #expect(unread == Array(sent.dropFirst(Self.markedIndex + 1)))
    }

    @Test("a message that one device marks read is read on each device: the inbox of another device omits it")
    func aMarkOfOneDeviceIsReadOnEachDevice() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary()
        directory.register(target)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: target.id, in: directory)
        let otherDevice = GraphQLViewer(clientId: Self.otherClientID, trust: .userDevice)

        _ = try await Self.mark(
            Self.input(of: sent[Self.markedIndex], in: target.id), viewer: Self.deviceViewer, in: directory)
        let reply = try await GraphQLReply.run(
            "{ inbox(sessionId: \"\(target.id.ulidString)\") { id } }", viewer: otherDevice,
            on: SessionsGraph.endpoint(of: directory))

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(
            try reply.list("inbox").map { $0["id"] as? String }
                == (sent[..<Self.markedIndex] + sent[(Self.markedIndex + 1)...]).map { $0.description })
    }

    @Test("editMessage is an alias of updateMessage")
    func editMessageIsAnAlias() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary()
        directory.register(target)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: target.id, in: directory)
        let alias = "editMessage"

        let reply = try await Self.mark(
            field: alias, Self.input(of: sent[Self.markedIndex], in: target.id), viewer: Self.deviceViewer,
            in: directory)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(reply.rewrote(alias, to: Self.mutation))
    }

    // MARK: - The refusals

    @Test("updateMessage from an external client is EXTERNAL_CLIENT_READ_ONLY and marks nothing")
    func anExternalClientIsRefused() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary()
        directory.register(target)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: target.id, in: directory)

        let reply = try await Self.mark(
            Self.input(of: sent[Self.markedIndex], in: target.id),
            viewer: GraphQLViewer.external(owning: [target.id.ulidString]), in: directory)

        #expect(reply.codes == [Self.externalCode])
        #expect(try await Fixtures.unreadIDs(to: target.id, in: directory) == sent)
    }

    @Test("updateMessage of the agent for another session is INVALID_SESSION and marks nothing")
    func theAgentCannotMarkAnotherSession() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: other.id, in: directory)

        let reply = try await Fixtures.asCaller(in: directory) { _ in
            try await Self.mark(Self.input(of: sent[Self.markedIndex], in: other.id), in: directory)
        }

        #expect(reply.codes == [Self.invalidCode])
        #expect(try await Fixtures.unreadIDs(to: other.id, in: directory) == sent)
    }

    @Test("updateMessage with read false is INVALID_SESSION and marks nothing")
    func readFalseIsRefused() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary()
        directory.register(target)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: target.id, in: directory)

        let reply = try await Self.mark(
            Self.input(of: sent[Self.markedIndex], in: target.id, read: false), viewer: Self.deviceViewer,
            in: directory)

        #expect(reply.codes == [Self.invalidCode])
        #expect(try await Fixtures.unreadIDs(to: target.id, in: directory) == sent)
    }

    @Test("updateMessage with an id that no message to the session has is NOT_FOUND")
    func anUnknownMessageIsNotFound() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary()
        directory.register(target)

        let reply = try await Self.mark(
            Self.input(of: MailID(ULID()), in: target.id), viewer: Self.deviceViewer, in: directory)

        #expect(reply.codes == [Self.notFoundCode])
    }
}
