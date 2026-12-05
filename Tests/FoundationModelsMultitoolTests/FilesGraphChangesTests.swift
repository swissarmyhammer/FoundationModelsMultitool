// `FilesGraphChangesTests` — the change feed of the `files` GraphQL endpoint
// (MT-11, EXTRAS-9 rule 9): the root `cursor` query and the
// `changes(after:)` subscription, whose ids are the paths of the tree.
//
// Each case except the last gives the endpoint no watch of the disk and
// examines the tree again by hand, so the case knows when each change is in
// the log. The last case uses the FSEvents watch of the system, and reads the
// first event of its subscription.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the change feed of ``FilesGraph``.
@Suite("FilesGraphChangesTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphChangesTests {

    /// The subscription that each case sends.
    private static let subscription =
        "subscription($after: String) { changes(after: $after) { cursor at added changed removed } }"

    /// Starts the subscription of an endpoint after a cursor.
    ///
    /// - Parameters:
    ///   - graph: The endpoint.
    ///   - cursor: The cursor to resume after.
    /// - Returns: The stream of the responses.
    private static func subscribe(to graph: FilesGraph, after cursor: String) async throws -> AsyncThrowingStream<
        String, Error
    > {
        try await graph.subscribe(
            query: subscription, variables: ["after": .string(cursor)], operationName: nil, viewer: nil)
    }

    /// Reads the next change of a subscription.
    ///
    /// - Parameter iterator: The iterator of the stream of the responses.
    /// - Returns: The change object of the next response.
    private static func nextChange(
        of iterator: inout AsyncThrowingStream<String, Error>.AsyncIterator
    ) async throws -> [String: Any] {
        let response = try #require(try await iterator.next())
        return try GraphQLReply(json: response).object("changes")
    }

    @Test("a new file after the cursor is one added id: its path")
    func aNewFileIsAdded() async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("a.txt")
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try setup.write("b.txt")
        await setup.graph.changes.rescan()

        var iterator = try await Self.subscribe(to: setup.graph, after: cursor).makeAsyncIterator()
        let change = try await Self.nextChange(of: &iterator)

        #expect(
            [change["added"], change["changed"], change["removed"]] as? [[String]] == [["b.txt"], [], []])
    }

    @Test("a file whose content changes after the cursor is one changed id")
    func aChangedFileIsChanged() async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("a.txt", text: "one\n")
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try setup.write("a.txt", text: "one and two\n")
        await setup.graph.changes.rescan()

        var iterator = try await Self.subscribe(to: setup.graph, after: cursor).makeAsyncIterator()
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["changed"] as? [String] == ["a.txt"])
    }

    @Test("a removed folder after the cursor removes the folder and each of its files")
    func aRemovedFolderIsRemoved() async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("Docs/a.md")
        try setup.write("keep.txt")
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try FileManager.default.removeItem(at: setup.root.appendingPathComponent("Docs"))
        await setup.graph.changes.rescan()

        var iterator = try await Self.subscribe(to: setup.graph, after: cursor).makeAsyncIterator()
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["removed"] as? [String] == ["Docs", "Docs/a.md"])
    }

    @Test("an examination that finds no difference records no change: the cursor stays")
    func noDifferenceGivesNoChange() async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("a.txt")
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        await setup.graph.changes.rescan()

        #expect(try await GraphQLReply.cursor(of: setup.graph) == cursor)
    }

    @Test("each change gives the cursor that resumes after it")
    func eachChangeGivesItsCursor() async throws {
        let setup = FilesGraphTests.Setup()
        let first = try await GraphQLReply.cursor(of: setup.graph)
        try setup.write("a.txt")
        await setup.graph.changes.rescan()
        try setup.write("b.txt")
        await setup.graph.changes.rescan()
        var all = try await Self.subscribe(to: setup.graph, after: first).makeAsyncIterator()
        let resume = try #require(try await Self.nextChange(of: &all)["cursor"] as? String)

        var resumed = try await Self.subscribe(to: setup.graph, after: resume).makeAsyncIterator()
        let change = try await Self.nextChange(of: &resumed)

        #expect(change["added"] as? [String] == ["b.txt"])
    }

    @Test("a cursor of another feed ends the subscription with RESYNC_REQUIRED")
    func aForeignCursorNeedsAResync() async throws {
        let other = try await GraphQLReply.cursor(of: FilesGraphTests.Setup().graph)
        let setup = FilesGraphTests.Setup()

        var iterator = try await Self.subscribe(to: setup.graph, after: other).makeAsyncIterator()
        let response = try #require(try await iterator.next())

        #expect(try GraphQLReply(json: response).codes == ["RESYNC_REQUIRED"])
    }

    @Test("a file written on the disk reaches the subscription through the FSEvents watch")
    func theWatchOfTheSystemGivesAChange() async throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesGraphChangesTests"))
        let graph = FilesGraph(context: FileContext(root: root))
        let cursor = try await GraphQLReply.cursor(of: graph)
        var iterator = try await Self.subscribe(to: graph, after: cursor).makeAsyncIterator()

        try Data("new\n".utf8).write(to: root.appendingPathComponent("new.txt"))
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["added"] as? [String] == ["new.txt"])
    }
}
