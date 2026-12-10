// `ShareNoticeTests` — the person notice of a model's share of a session
// (TestudoApp D78 (c); Extras `PersonNotice`): a share publishes the content
// of a session as an iCloud link outside the Mac, so the person must see it.
// Each share change of the `sessions` tool and of the `sessions` endpoint
// (add, update, remove) posts one notice to the sink of the host after the
// write. A change that fails posts none, a person's own change posts none, and
// a message posts none.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

@Suite("ShareNoticeTests", .ownsTemporaryDirectories)
struct ShareNoticeTests {
    /// The session fixtures.
    private typealias Fixtures = SessionsToolFixtures

    /// The items and the notices of the cases.
    private typealias NoticeCases = NoticeFixtures

    /// The text of the message of the message case.
    private static let messageText = "Is the parser done?"

    /// The error of the failing sharer.
    private static let failure = SessionSharerFailure(description: "iCloud is not available")

    // MARK: - The cases

    /// One change of a share, as a tool op and as a mutation of the endpoint.
    struct ShareCase: Sendable, CustomTestStringConvertible {
        /// The op of the tool operation.
        let op: String

        /// The mutation document, with the id of the session in the variable `id`.
        let mutation: String

        /// True when the target session has a share before the call.
        let startsShared: Bool

        /// The kind of the notice.
        let kind: PersonNotice.Kind

        /// The text of the notice for the person.
        let text: String

        /// The name of the case in the test report.
        var testDescription: String { op }

        /// The payload of the tool call.
        ///
        /// - Parameter target: The id of the target session.
        /// - Returns: The payload.
        /// - Throws: A payload that is not JSON.
        func payload(target: ULID) throws -> GeneratedContent {
            try GeneratedContent(json: #"{"op": "\#(op)", "id": "\#(target.ulidString)"}"#)
        }

        /// The shares of the sharer before the call.
        ///
        /// - Parameter target: The id of the target session.
        /// - Returns: The share of the target session when the case starts shared, else none.
        func shares(of target: ULID) -> [ULID: SessionShare] {
            startsShared ? [target: RecordingSessionSharer.share(of: target, options: .defaults)] : [:]
        }
    }

    /// Each change of a share.
    static let cases = [
        ShareCase(
            op: "add share", mutation: "mutation($id: ID!) { addShare(input: {id: $id}) { id } }",
            startsShared: false, kind: .added,
            text: "The agent added the share of the session \u{201C}\(NoticeCases.sessionTitle)\u{201D}."),
        ShareCase(
            op: "edit share", mutation: "mutation($id: ID!) { updateShare(input: {id: $id}) { id } }",
            startsShared: true, kind: .changed,
            text: "The agent changed the share of the session \u{201C}\(NoticeCases.sessionTitle)\u{201D}."),
        ShareCase(
            op: "remove share", mutation: "mutation($id: ID!) { removeShare(input: {id: $id}) { id } }",
            startsShared: true, kind: .deletedForGood,
            text:
                "The agent deleted the share of the session \u{201C}\(NoticeCases.sessionTitle)\u{201D} for good."),
    ]

    // MARK: - Helpers

    /// Runs one tool call of a case as the agent of a caller session, and gives the posts to the sink.
    ///
    /// - Parameters:
    ///   - shareCase: The case.
    ///   - sharer: The sharer of the tool, given the shares of the case.
    /// - Returns: The posts, and the target session.
    /// - Throws: An error of the call.
    private static func toolPosts(
        of shareCase: ShareCase, sharer: ([ULID: SessionShare]) -> any SessionSharer
    ) async throws -> (posted: [PersonNotice], target: ULID) {
        let (directory, target) = try await NoticeCases.sessionDirectory()
        let tool = try SessionsTool(directory: directory, sharer: sharer(shareCase.shares(of: target.id)))
        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await tool.call(arguments: try shareCase.payload(target: target.id))
            return sink.notices
        }
        return (posted, target.id)
    }

    /// Runs the mutation of a case on the endpoint, as the agent of a caller session or as a person, and gives the
    /// posts to the sink.
    ///
    /// - Parameters:
    ///   - shareCase: The case.
    ///   - viewer: The viewer of the call: `nil` for a model, a client for a person.
    ///   - sharer: The sharer of the endpoint, given the shares of the case.
    /// - Returns: The posts, and the target session.
    /// - Throws: An error of the call.
    private static func mutationPosts(
        of shareCase: ShareCase, viewer: GraphQLViewer?, sharer: ([ULID: SessionShare]) -> any SessionSharer
    ) async throws -> (posted: [PersonNotice], target: ULID) {
        let (directory, target) = try await NoticeCases.sessionDirectory()
        let graph = SessionsGraph.endpoint(of: directory, sharer: sharer(shareCase.shares(of: target.id)))
        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await graph.execute(
                query: shareCase.mutation, variables: ["id": .string(target.id.ulidString)], operationName: nil,
                viewer: viewer)
            return sink.notices
        }
        return (posted, target.id)
    }

    /// Gives a sharer that keeps the shares of a case.
    ///
    /// - Parameter shares: The shares.
    /// - Returns: The sharer.
    private static func recording(_ shares: [ULID: SessionShare]) -> any SessionSharer {
        RecordingSessionSharer(shares: shares)
    }

    /// Gives a sharer that reads the shares of a case, and whose each write fails.
    ///
    /// - Parameter shares: The shares.
    /// - Returns: The sharer.
    private static func failing(_ shares: [ULID: SessionShare]) -> any SessionSharer {
        FailingSessionSharer(failure: failure, failsRead: false, readShare: shares.values.first)
    }

    // MARK: - The tool

    @Test("each share operation of the sessions tool posts one notice with its kind", arguments: cases)
    func eachToolOperationPostsOneNotice(_ shareCase: ShareCase) async throws {
        let (posted, target) = try await Self.toolPosts(of: shareCase, sharer: Self.recording)

        #expect(posted == [NoticeCases.shareNotice(target, as: shareCase.kind)])
    }

    @Test("the notice of each share operation of the sessions tool has the text for the person", arguments: cases)
    func eachToolNoticeHasTheText(_ shareCase: ShareCase) async throws {
        let (posted, _) = try await Self.toolPosts(of: shareCase, sharer: Self.recording)

        #expect(posted.map(\.text) == [shareCase.text])
    }

    @Test("a share operation of the sessions tool whose write fails posts no notice", arguments: cases)
    func aFailedToolOperationPostsNoNotice(_ shareCase: ShareCase) async throws {
        let (posted, _) = try await Self.toolPosts(of: shareCase, sharer: Self.failing)

        #expect(posted.isEmpty)
    }

    // MARK: - The endpoint

    @Test("each model's share mutation of the sessions endpoint posts one notice with its kind", arguments: cases)
    func eachMutationPostsOneNotice(_ shareCase: ShareCase) async throws {
        let (posted, target) = try await Self.mutationPosts(of: shareCase, viewer: nil, sharer: Self.recording)

        #expect(posted == [NoticeCases.shareNotice(target, as: shareCase.kind)])
    }

    @Test("the notice of each model's share mutation has the text for the person", arguments: cases)
    func eachMutationNoticeHasTheText(_ shareCase: ShareCase) async throws {
        let (posted, _) = try await Self.mutationPosts(of: shareCase, viewer: nil, sharer: Self.recording)

        #expect(posted.map(\.text) == [shareCase.text])
    }

    @Test("a model's share mutation whose write fails posts no notice", arguments: cases)
    func aFailedMutationPostsNoNotice(_ shareCase: ShareCase) async throws {
        let (posted, _) = try await Self.mutationPosts(of: shareCase, viewer: nil, sharer: Self.failing)

        #expect(posted.isEmpty)
    }

    @Test("a person's own share mutation posts no notice", arguments: cases)
    func aPersonsMutationPostsNoNotice(_ shareCase: ShareCase) async throws {
        let (posted, _) = try await Self.mutationPosts(
            of: shareCase, viewer: NoticeCases.person, sharer: Self.recording)

        #expect(posted.isEmpty)
    }

    // MARK: - Messages

    @Test("a message that the agent sends to a session posts no notice")
    func aMessagePostsNoNotice() async throws {
        let (directory, target) = try await NoticeCases.sessionDirectory()
        let tool = try SessionsTool(directory: directory)

        let posted = try await KeepingNoticeSink.withCaller(in: directory) { sink, _ in
            _ = try await tool.call(
                arguments: Fixtures.payload(
                    "send message", [("to", target.id.ulidString), ("message", Self.messageText)]))
            try #require(try await directory.inbox(of: target.id, markRead: false).count == 1)
            return sink.notices
        }

        #expect(posted.isEmpty)
    }
}
