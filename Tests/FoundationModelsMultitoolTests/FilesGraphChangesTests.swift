// `FilesGraphChangesTests` — the change feed of the `files` GraphQL endpoint
// (MT-11, EXTRAS-9 rule 9): the root `cursor` query and the
// `changes(after:)` subscription, whose ids are the paths of the tree.
//
// Most cases give the endpoint no watch of the disk and examine the tree again
// by hand, so the case knows when each change is in the log. The cases of the
// watch use a folder watcher with a fake FSEvents service
// (`FolderWatchTestSupport.GivenFolderEvents`): they give each event and each
// proof themselves. No case waits for an event of the system, because the
// system decides when it gives one, and a busy system can give none for more
// than a minute (task `^2rh1e53`).

import CoreServices
import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Logging
import TelemetryTestSupport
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

    /// One more change than the 1 024 that the log kept before. The log
    /// (Extras `KeyedChangeLog`) keeps the newest change of each path and no
    /// count, so no number of changes makes a cursor too old.
    private static let changesPastTheOldLog = 1025

    @Test("a cursor before more than 1 024 changes of one file gives its newest change, not RESYNC_REQUIRED")
    func aCursorFarBehindGivesTheNewestChange() async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("a.txt", text: "x")
        let old = try await GraphQLReply.cursor(of: setup.graph)
        // Each write has a new length, so each examination finds a change.
        for length in 2...(Self.changesPastTheOldLog + 1) {
            try setup.write("a.txt", text: String(repeating: "x", count: length))
            await setup.graph.changes.rescan()
        }
        let newest = try await GraphQLReply.cursor(of: setup.graph)

        var iterator = try await Self.subscribe(to: setup.graph, after: old).makeAsyncIterator()
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["cursor"] as? String == newest)
    }

    // MARK: - The watch of the disk

    /// An endpoint whose folder watcher has a fake FSEvents service: the case
    /// gives each event and each proof itself. The clock of the markers ends
    /// no pause, so the watcher writes only the first marker of each stream.
    private struct GivenWatch {
        /// The session folder and its file context.
        let setup = FilesGraphTests.Setup()

        /// The fake FSEvents service of the watcher.
        let service: GivenFolderEvents

        /// The folder watcher of the endpoint.
        let watcher: FolderWatcher

        /// The endpoint over the session folder.
        let graph: FilesGraph

        /// Makes the endpoint.
        ///
        /// - Parameters:
        ///   - service: The fake FSEvents service. The default writes each
        ///     marker and gives no event.
        ///   - batchLogger: The logger of the reads that the batches start,
        ///     or `nil` for the logger of the library.
        init(service: GivenFolderEvents = GivenFolderEvents(), batchLogger: Logger? = nil) {
            self.service = service
            watcher = FolderWatcher(events: service, clock: GivenClock())
            graph = FilesGraph(context: setup.context, folderWatch: .watcher(watcher), batchLogger: batchLogger)
        }

        /// The URL of a path in the session folder.
        ///
        /// - Parameter path: The path, relative to the session folder.
        /// - Returns: The URL.
        func url(_ path: String) -> URL {
            setup.root.appendingPathComponent(path)
        }
    }

    /// The stream loses the events of two files before its proof. The read
    /// at the proof finds the two files, in one change.
    @Test("a change before the proof of the stream comes at the batch live, as one change")
    func aChangeBeforeTheProofComesAtLive() async throws {
        let watch = GivenWatch()
        let cursor = try await GraphQLReply.cursor(of: watch.graph)
        var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()

        try watch.setup.write("a.txt")
        try watch.setup.write("b.txt")
        _ = await watch.service.nextMarker()
        watch.service.give(markerOf: watch.setup.root)
        let change = try await Self.nextChange(of: &iterator)

        #expect(
            [change["added"], change["changed"], change["removed"]] as? [[String]] == [["a.txt", "b.txt"], [], []])
        #expect(Array(watch.watcher.states.values) == [.live])
    }

    /// FSEvents tells that it dropped events, and gives no event of the file.
    /// The read after the change finds no more difference: the cursor stays.
    @Test("a lost event gives a full read of the tree, and the change comes")
    func aLostEventGivesOneFullRead() async throws {
        let watch = GivenWatch()
        let cursor = try await GraphQLReply.cursor(of: watch.graph)
        var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()

        try watch.setup.write("a.txt")
        watch.service.give([
            watch.service.event(FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped), at: "/")
        ])
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["added"] as? [String] == ["a.txt"])
        #expect(try await GraphQLReply.cursor(of: watch.graph) == change["cursor"] as? String)
    }

    /// The system refuses each marker. A watch of a second folder starts a new
    /// stream, and the watcher sends the refusal of the session folder again
    /// for that stream. Then the case gives a real event of a file. The case
    /// counts the streams and the markers while both watches live: the stop
    /// of one of them starts a third stream at a time that the watcher decides
    /// (FolderWatch `shrinkStream()`).
    @Test("a refused marker goes to the log one time, also at a new stream, and the events of the folder still come")
    func aRefusedMarkerIsLoggedOneTime() async throws {
        let service = GivenFolderEvents(refusingMarkersWith: FolderMarkerFailure(code: EPERM))
        let other = FilesGraphTests.Setup().root

        let (records, change, streams) = try await TelemetryCapture.run(forbidding: []) { context in
            let watch = GivenWatch(service: service, batchLogger: context.logger)
            let cursor = try await GraphQLReply.cursor(of: watch.graph)
            var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()
            _ = await watch.service.nextMarker()
            let otherWatch = try await watch.watcher.watch(other)
            _ = await watch.service.nextMarker()
            _ = await watch.service.nextMarker()
            try watch.setup.write("new.txt")
            watch.service.give(changeAt: watch.url("new.txt"))
            let change = try await Self.nextChange(of: &iterator)
            let streams = (
                started: service.startedPaths.count,
                rootMarkers: service.markerPaths.filter { $0 == FolderWatcher.eventPath(of: watch.setup.root) }.count
            )
            withExtendedLifetime(otherWatch) {}
            return (LogReadback.records(.filesFolderNotWatched, in: context), change, streams)
        }

        #expect(streams.started == 2)
        #expect(streams.rootMarkers == 2)
        #expect(change["added"] as? [String] == ["new.txt"])
        #expect(records.map(\.level) == [.warning])
        #expect(
            records.first?.metadata[MultitoolTelemetry.LogMetadataKey.posixCode.rawValue] == "\(EPERM)")
    }

    @Test("a watch that cannot start ends each changes subscription with WATCH_NOT_STARTED, and goes to the log")
    func aWatchThatCannotStartEndsTheFeed() async throws {
        let service = GivenFolderEvents()
        service.refuseStarts()
        let watch = GivenWatch(service: service)

        let (records, codes) = try await TelemetryCapture.run(forbidding: []) { context in
            let cursor = try await GraphQLReply.cursor(of: watch.graph)
            var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()
            let response = try #require(try await iterator.next())
            return (LogReadback.records(.filesWatchNotStarted, in: context), try GraphQLReply(json: response).codes)
        }

        #expect(codes == ["WATCH_NOT_STARTED"])
        #expect(records.map(\.level) == [.error])
    }

    /// The case gives no proof, so the folder stays "not watched".
    @Test("cursor, changes and a mutation do not wait for the proof of the stream")
    func theFeedDoesNotWaitForTheProof() async throws {
        let watch = GivenWatch()
        let cursor = try await GraphQLReply.cursor(of: watch.graph)
        var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()

        let reply = try await GraphQLReply.run(
            #"mutation { addFile(input: { id: "a.md", content: "x" }) { id } }"#, on: watch.graph)
        let change = try await Self.nextChange(of: &iterator)

        #expect(reply.codes.isEmpty)
        #expect(change["added"] as? [String] == ["a.md"])
        #expect(Array(watch.watcher.states.values) == [.notWatched(nil)])
    }

    /// The watch starts before the first read, thus no change is between the
    /// two.
    @Test("a file written during the start of the watch is in the first tree")
    func aFileDuringTheStartIsInTheFirstTree() async throws {
        let watch = GivenWatch()
        watch.service.onStart { _ in
            #expect(throws: Never.self) { try watch.setup.write("a.txt") }
        }
        let cursor = try await GraphQLReply.cursor(of: watch.graph)
        try watch.setup.write("b.txt")
        await watch.graph.changes.rescan()

        var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["added"] as? [String] == ["b.txt"])
    }

    // MARK: - The watcher of the host, the logger and the one waiting read

    @Test("withFiles watches the session folder with the folder watcher that the host gives")
    func theHostWatcherIsUsed() async throws {
        let root = FilesGraphTests.Setup().root
        let service = GivenFolderEvents()
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .watcher(FolderWatcher(events: service, clock: GivenClock())))
            .buildRegistry()
        let endpoint = try #require(registry.graphQLGroups.first { $0.name == "files" }?.endpoint(nil))

        _ = try await GraphQLReply.cursor(of: endpoint)

        #expect(service.startedPaths == [[FolderWatcher.eventPath(of: root)]])
    }

    @Test("the change feed with the watcher of the host watches the disk")
    func theHostWatcherWatchesTheDisk() async throws {
        let watch = GivenWatch()

        _ = try await GraphQLReply.cursor(of: watch.graph)

        #expect(await watch.graph.changes.isWatchingTheDisk)
    }

    /// `FolderWatcher.watch(_:)` throws `FolderWatchError.cancelled` in a
    /// cancelled task. The start of the feed is not such a task.
    @Test("a first call whose task is cancelled still starts the watch of the disk")
    func aCancelledFirstCallStillStartsTheWatch() async throws {
        let watch = GivenWatch()

        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = await watch.graph.changes.readyLog
        }.value

        #expect(await watch.graph.changes.isWatchingTheDisk)
    }

    @Test("the change feed with no watch starts no stream")
    func noWatchStartsNoStream() async throws {
        let graph = try FilesCapability(root: FilesGraphTests.Setup().root, deniedPaths: .none, folderWatch: .none).graph

        _ = try await GraphQLReply.cursor(of: graph)

        #expect(await !graph.changes.isWatchingTheDisk)
    }

    @Test("with no watch, the change of a mutation still comes in the change feed")
    func noWatchKeepsTheChangesOfTheTools() async throws {
        let root = FilesGraphTests.Setup().root
        let graph = try FilesCapability(root: root, deniedPaths: .none, folderWatch: .none).graph
        let cursor = try await GraphQLReply.cursor(of: graph)
        var iterator = try await Self.subscribe(to: graph, after: cursor).makeAsyncIterator()

        _ = try await GraphQLReply.run(#"mutation { addFile(input: { id: "a.md", content: "x" }) { id } }"#, on: graph)
        let change = try await Self.nextChange(of: &iterator)

        #expect(change["added"] as? [String] == ["a.md"])
    }

    /// The first call binds the logger of its capture, as a `runCode` call
    /// does. After its end, a new stream refuses the marker, and the read of
    /// that batch logs.
    @Test("a read of a batch after the end of the first call does not log to the logger of that call")
    func aLaterReadDoesNotLogToTheFirstCall() async throws {
        let watch = GivenWatch()
        let other = FilesGraphTests.Setup().root
        let (first, cursor) = try await TelemetryCapture.run(forbidding: []) { context in
            let cursor = try await MultitoolTelemetry.$boundLogger.withValue(context.logger) {
                try await GraphQLReply.cursor(of: watch.graph)
            }
            _ = await watch.service.nextMarker()
            return (context, cursor)
        }
        var iterator = try await Self.subscribe(to: watch.graph, after: cursor).makeAsyncIterator()

        watch.service.refuseMarkers(with: FolderMarkerFailure(code: EPERM))
        let otherWatch = try await watch.watcher.watch(other)
        _ = await watch.service.nextMarker()
        _ = await watch.service.nextMarker()
        try watch.setup.write("new.txt")
        watch.service.give(changeAt: watch.url("new.txt"))
        let change = try await Self.nextChange(of: &iterator)
        withExtendedLifetime(otherWatch) {}

        #expect(change["added"] as? [String] == ["new.txt"])
        #expect(LogReadback.records(.filesFolderNotWatched, in: first).isEmpty)
    }

    /// A mutation holds the line, so the read of the first batch waits. Five
    /// more batches come in that time. A refused marker of a new stream comes
    /// last, and its log record tells that the reader took each batch before
    /// it. Then the mutation ends. The case counts the streams while both
    /// watches live: the stop of one of them starts a third stream at a time
    /// that the watcher decides (FolderWatch `shrinkStream()`).
    @Test("many batches while a read of a batch waits give exactly one more read")
    func manyBatchesGiveOneRead() async throws {
        let service = GivenFolderEvents()
        let other = FilesGraphTests.Setup().root

        let (reads, streams) = try await TelemetryCapture.run(forbidding: []) { context in
            let watch = GivenWatch(service: service, batchLogger: context.logger)
            _ = try await GraphQLReply.cursor(of: watch.graph)
            _ = await service.nextMarker()
            let gate = FolderWatchTestSupport.TestGate()
            let arrival = gate.entry
            let (held, release) = AsyncStream.makeStream(of: Void.self)
            let changes = watch.graph.changes
            let write = Task {
                try await changes.record {
                    arrival.recordArrival()
                    for await _ in held {}
                }
            }
            await gate.waitForArrival()

            try watch.setup.write("a.txt")
            for _ in 0..<5 {
                service.give(changeAt: watch.url("a.txt"))
            }
            service.refuseMarkers(with: FolderMarkerFailure(code: EPERM))
            let otherWatch = try await watch.watcher.watch(other)
            await context.wait { LogReadback.records(.filesFolderNotWatched, in: $0).count == 1 }
            release.finish()
            gate.release()
            try await write.value
            await watch.graph.changes.rescan()
            let streams = service.startedPaths.count
            withExtendedLifetime(otherWatch) {}
            return (await watch.graph.changes.batchReadCount, streams)
        }

        #expect(reads == 1)
        #expect(streams == 2)
    }
}
