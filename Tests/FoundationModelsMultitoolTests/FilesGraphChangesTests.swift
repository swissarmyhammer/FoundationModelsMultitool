// `FilesGraphChangesTests` — the change feed of the `files` GraphQL endpoint
// (MT-11, EXTRAS-9 rule 9): the root `cursor` query and the
// `changes(after:)` subscription, whose ids are the paths of the tree.
//
// Most cases give the endpoint no watch of the disk and examine the tree again
// by hand, so the case knows when each change is in the log. The cases of the
// watch give each event themselves. No case waits for an event of the system,
// because the system decides when it gives one, and a busy system can give none
// for more than a minute (task `^2rh1e53`).

import CoreServices
import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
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
    static func subscribe(to graph: FilesGraph, after cursor: String) async throws -> AsyncThrowingStream<
        String, Error
    > {
        try await graph.subscribe(
            query: subscription, variables: ["after": .string(cursor)], operationName: nil, viewer: nil)
    }

    /// Reads the next change of a subscription.
    ///
    /// - Parameter iterator: The iterator of the stream of the responses.
    /// - Returns: The change object of the next response.
    static func nextChange(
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

    // MARK: - The watch of the disk

    /// A watch that the case controls: it keeps the change handler of the feed,
    /// and calls it when the case says that the disk changed.
    private final class ManualWatch: Sendable {
        /// What the feed gives to the start of the watch.
        private struct Start: Sendable {
            /// The folder to watch.
            let root: URL

            /// The change handler of the feed.
            let onChange: @Sendable () -> Void
        }

        /// The start of the watch, or `nil` before it.
        private let started = Mutex<Start?>(nil)

        /// The folder that the feed watches, or `nil` before the start.
        var root: URL? { started.withLock { $0?.root } }

        /// Starts this watch. The feed needs no stream of the system for it.
        var starter: FolderTreeWatch.Starter {
            { root, onChange in
                self.started.withLock { $0 = Start(root: root, onChange: onChange) }
                return nil
            }
        }

        /// Tells the feed that the disk changed.
        func tell() throws {
            let start = started.withLock { $0 }
            try #require(start).onChange()
        }
    }

    @Test("an event of the watch gives the change of the disk to the subscription")
    func anEventOfTheWatchGivesAChange() async throws {
        let setup = FilesGraphTests.Setup()
        let watch = ManualWatch()
        let graph = FilesGraph(context: setup.context, watch: watch.starter)
        let cursor = try await GraphQLReply.cursor(of: graph)
        var iterator = try await Self.subscribe(to: graph, after: cursor).makeAsyncIterator()

        try setup.write("new.txt")
        try watch.tell()
        let change = try await Self.nextChange(of: &iterator)

        #expect(watch.root == setup.root)
        #expect(change["added"] as? [String] == ["new.txt"])
    }

    /// The watch starts before the first read, thus no change is between the
    /// two. An event during the first read waits for its end, and then reads the
    /// tree again.
    @Test("a file written during the start of the watch is in the first tree, and an event then is no change")
    func aFileDuringTheStartIsInTheFirstTree() async throws {
        let setup = FilesGraphTests.Setup()
        let graph = FilesGraph(context: setup.context) { _, onChange in
            #expect(throws: Never.self) { try setup.write("a.txt") }
            onChange()
            return nil
        }
        let cursor = try await GraphQLReply.cursor(of: graph)
        try setup.write("b.txt")
        await graph.changes.rescan()

        var iterator = try await Self.subscribe(to: graph, after: cursor).makeAsyncIterator()
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["added"] as? [String] == ["b.txt"])
    }

    /// The case examines only how the stream starts. It waits for no event.
    @Test("the stream of the system watches the folder, from an event before its start")
    func theStreamStartsAtAKnownEvent() throws {
        let root = FilesGraphTests.Setup().root

        let started = FolderTreeWatch.fileSystemEvents(root) {}
        let watch = try #require(started)

        #expect(FSEventStreamCopyPathsBeingWatched(watch.stream) as? [String] == [root.path])
        #expect(FSEventStreamGetLatestEventId(watch.stream) != FSEventStreamEventId(kFSEventStreamEventIdSinceNow))
    }

    /// A value that tells when it goes away.
    private final class ReleaseWitness: Sendable {
        /// Called when the value goes away.
        private let onRelease: @Sendable () -> Void

        /// Makes the value.
        ///
        /// - Parameter onRelease: Called when the value goes away.
        init(onRelease: @escaping @Sendable () -> Void) {
            self.onRelease = onRelease
        }

        deinit { onRelease() }
    }

    /// The case holds the queue of the watch, as a call in progress does. It
    /// waits for no event and for no time.
    @Test("the change handler stays until the queue of the released watch is free")
    func theReleaseOfTheHandlerWaitsForTheQueue() async throws {
        let root = FilesGraphTests.Setup().root
        let isReleased = Mutex(false)
        let (releases, release) = AsyncStream.makeStream(of: Void.self)
        let queue = try {
            let witness = ReleaseWitness {
                isReleased.withLock { $0 = true }
                release.finish()
            }
            let started = FolderTreeWatch.fileSystemEvents(root) { withExtendedLifetime(witness) {} }
            let watch = try #require(started)
            watch.queue.suspend()
            return watch.queue
        }()

        let isReleasedDuringTheCall = isReleased.withLock { $0 }
        queue.resume()
        for await _ in releases {}

        #expect(!isReleasedDuringTheCall)
        #expect(isReleased.withLock { $0 })
    }
}
