// `SessionsToolMessageEditTests` — the behavioral suite of the `edit message`
// operation of the `sessions` tool: the mark of some messages read
// (`SessionDirectory.markRead(_:of:)`).
//
// Each case uses its own `InMemorySessionDirectory`, and reads the inbox of the
// caller in the directory after the call, so it proves the mark and not only
// the text of the answer. No case waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `edit message` of the `sessions` tool.
@Suite("SessionsToolMessageEditTests", .ownsTemporaryDirectories)
struct SessionsToolMessageEditTests {

    // MARK: - Constants

    /// The shared fixtures of the sessions tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of the operation.
    private static let editMessageOp = "edit message"

    /// The count of the messages that each case sends to the caller.
    private static let sentCount = 3

    /// The index of the message that a case marks: the middle message.
    private static let markedIndex = 1

    /// The code of an argument that is not valid.
    private static let invalidCode = "INVALID_SESSION"

    /// The code of a message that the caller did not get.
    private static let notFoundCode = "NOT_FOUND"

    /// The start of the answer of a mark.
    private static let markedWords = "Messages marked read:"

    /// A message id that no message has.
    private static let absentID = ULID()

    // MARK: - Helpers

    /// Calls `edit message` as the caller of the current context.
    ///
    /// - Parameters:
    ///   - fields: The fields of the call.
    ///   - tool: The tool.
    /// - Returns: The answer.
    /// - Throws: What the tool throws.
    private static func editMessage(
        _ fields: [(String, any ConvertibleToGeneratedContent)], with tool: SessionsTool
    ) async throws -> String {
        try await tool.call(arguments: Fixtures.payload(editMessageOp, fields))
    }

    // MARK: - The marks

    @Test("edit message with read true marks only that message read")
    func readTrueMarksOnlyThatMessage() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let (sent, unread) = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            _ = try await Self.editMessage(
                [("id", sent[Self.markedIndex].description), ("read", true)], with: tool)
            return (sent, try await Fixtures.unreadIDs(to: callerID, in: directory))
        }

        #expect(unread == Array(sent[..<Self.markedIndex] + sent[(Self.markedIndex + 1)...]))
    }

    @Test("edit message with upTo marks the message and each message before it, and a later message stays unread")
    func upToMarksEachMessageBeforeIt() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let (sent, unread) = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            _ = try await Self.editMessage(
                [("id", sent[Self.markedIndex].description), ("read", true), ("upTo", true)], with: tool)
            return (sent, try await Fixtures.unreadIDs(to: callerID, in: directory))
        }

        #expect(unread == Array(sent.dropFirst(Self.markedIndex + 1)))
    }

    @Test("the answer of edit message names each message that the call marked read")
    func theAnswerNamesEachMarkedMessage() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let (sent, output) = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            let output = try await Self.editMessage(
                [("id", sent[Self.markedIndex].description), ("read", true), ("upTo", true)], with: tool)
            return (sent, output)
        }

        let marked = sent.prefix(Self.markedIndex + 1).map { $0.description }
        #expect(output.hasPrefix(Self.markedWords), "output was: \(output)")
        #expect(marked.allSatisfy { output.contains($0) }, "output was: \(output)")
        #expect(!output.contains(try #require(sent.last).description), "output was: \(output)")
    }

    @Test("edit message of a message that is read already says that the call marked none")
    func aReadMessageMarksNone() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            let id = try #require(sent.first).description
            _ = try await Self.editMessage([("id", id), ("read", true)], with: tool)
            return try await Self.editMessage([("id", id), ("read", true)], with: tool)
        }

        #expect(output.hasPrefix("\(Self.markedWords) 0."), "output was: \(output)")
    }

    // MARK: - The refusals

    @Test("edit message with read false is refused with INVALID_SESSION and marks nothing")
    func readFalseIsRefused() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let (sent, output, unread) = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            let output = try await Self.editMessage(
                [("id", sent[Self.markedIndex].description), ("read", false)], with: tool)
            return (sent, output, try await Fixtures.unreadIDs(to: callerID, in: directory))
        }

        #expect(output.hasPrefix(Self.invalidCode), "output was: \(output)")
        #expect(unread == sent)
    }

    @Test("edit message with an id that no message to the caller has gives NOT_FOUND")
    func anUnknownMessageIsNotFound() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await Self.editMessage([("id", Self.absentID.ulidString), ("read", true)], with: tool)
        }

        #expect(output.hasPrefix(Self.notFoundCode), "output was: \(output)")
        #expect(output.contains(Self.absentID.ulidString), "output was: \(output)")
    }

    @Test("edit message with the sessionId of another session is refused and marks nothing there")
    func anotherSessionIsRefused() async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary()
        directory.register(other)
        let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: other.id, in: directory)
        let tool = try SessionsTool(directory: directory)

        let output = try await Fixtures.asCaller(in: directory) { _ in
            try await Self.editMessage(
                [("id", sent[Self.markedIndex].description), ("sessionId", other.id.ulidString), ("read", true)],
                with: tool)
        }

        #expect(output.hasPrefix(Self.invalidCode), "output was: \(output)")
        #expect(try await Fixtures.unreadIDs(to: other.id, in: directory) == sent)
    }

    @Test("edit message with the sessionId of the caller marks the message")
    func theCallerSessionIDIsAccepted() async throws {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let unread = try await Fixtures.asCaller(in: directory) { callerID in
            let sent = try await Fixtures.sendUserMessages(Self.sentCount, to: callerID, in: directory)
            let id = try #require(sent.first).description
            _ = try await Self.editMessage(
                [("id", id), ("sessionId", callerID.ulidString), ("read", true)], with: tool)
            return try await Fixtures.unreadIDs(to: callerID, in: directory)
        }

        #expect(unread.count == Self.sentCount - 1)
    }

    @Test("edit message with no ToolContext gives a corrective that names the operation")
    func noCallerIsACorrective() async throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())

        let output = try await Self.editMessage([("id", Self.absentID.ulidString), ("read", true)], with: tool)

        #expect(output.contains(Self.editMessageOp), "output was: \(output)")
    }
}
