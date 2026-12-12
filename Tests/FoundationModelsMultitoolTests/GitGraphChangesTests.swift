// `GitGraphChangesTests` — the change feed of the `git` GraphQL endpoint
// (card `^dc0cpe0`, EXTRAS-9 rule 9): the root `cursor` query and the
// `changes(after:)` subscription, whose ids are `head`, `branch:<name>` and
// `status:<path>`.
//
// Each case gives the endpoint a folder watcher with a fake FSEvents service
// (`FolderWatchTestSupport.GivenFolderEvents`): the case gives each event
// itself, and no case waits for an event of the system.

import CoreServices
import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the change feed of ``GitGraph``.
@Suite("GitGraphChangesTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct GitGraphChangesTests {

    /// The subscription that each case sends.
    private static let subscription =
        "subscription($after: String) { changes(after: $after) { cursor at added changed removed } }"

    /// The branch that a case makes.
    private static let topicBranch = "topic"

    /// A second branch that a case makes.
    private static let otherBranch = "other"

    /// The file that each commit of the three-commit history changes.
    private static let trackedFile = "a.txt"

    /// The id of the change of a branch.
    ///
    /// - Parameter name: The name of the branch.
    /// - Returns: The id.
    private static func branchID(_ name: String) -> String {
        "branch:\(name)"
    }

    /// An endpoint over a repository, with a folder watcher that has a fake
    /// FSEvents service.
    private struct GivenWatch {
        /// The repository, which the case holds to its end.
        let repository: TemporaryGitRepository

        /// The fake FSEvents service of the watcher.
        let service: GivenFolderEvents

        /// The folder watcher of the endpoint.
        let watcher: FolderWatcher

        /// The endpoint over the work folder of the repository.
        let graph: GitGraph

        /// Makes the endpoint over the three-commit history.
        ///
        /// - Parameter service: The fake FSEvents service. The default writes
        ///   each marker and gives no event.
        init(service: GivenFolderEvents = GivenFolderEvents()) throws {
            repository = try GitTestHistory.makeThreeCommits().repository
            self.service = service
            watcher = FolderWatcher(events: service, clock: GivenClock())
            graph = GitGraph(root: repository.workDirectory, folderWatch: .watcher(watcher))
        }

        /// Gives the service an event of a path of the repository.
        ///
        /// - Parameter path: The path, relative to the work folder.
        func event(at path: String) {
            service.give(changeAt: repository.workDirectory.appendingPathComponent(path))
        }

        /// Reads the cursor, and starts a subscription after it.
        ///
        /// - Returns: The iterator of the stream of the responses.
        func subscribed() async throws -> AsyncThrowingStream<String, Error>.AsyncIterator {
            let cursor = try await GraphQLReply.cursor(of: graph)
            return try await graph.subscribe(
                query: GitGraphChangesTests.subscription, variables: ["after": .string(cursor)], operationName: nil,
                viewer: nil
            ).makeAsyncIterator()
        }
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

    /// The ids of a change, as the lists `added`, `changed` and `removed`.
    ///
    /// - Parameter change: The change object.
    /// - Returns: The three lists.
    private static func ids(of change: [String: Any]) -> [[String]] {
        [change["added"], change["changed"], change["removed"]].map { ids in ids as? [String] ?? [] }
    }

    // MARK: - What the entry says

    @Test("a new branch is one added id: branch:<name>")
    func aNewBranchIsOneAddedBranch() async throws {
        let watch = try GivenWatch()
        var iterator = try await watch.subscribed()

        try watch.repository.createBranch(named: Self.topicBranch)
        watch.event(at: ".git/refs/heads/\(Self.topicBranch)")
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [[Self.branchID(Self.topicBranch)], [], []])
    }

    @Test("a commit with a clean work tree gives the branch tip and HEAD changed")
    func aCommitGivesTheTipAndHead() async throws {
        let watch = try GivenWatch()
        var iterator = try await watch.subscribed()

        try watch.repository.write("committed\n", to: Self.trackedFile)
        try watch.repository.commit(message: "fourth")
        watch.event(at: ".git/refs/heads/\(TemporaryGitRepository.defaultBranch)")
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [[], [Self.branchID(TemporaryGitRepository.defaultBranch), "head"], []])
        #expect(try await GraphQLReply.cursor(of: watch.graph) == change["cursor"] as? String)
    }

    /// A commit writes the index and then the ref, so it can span batches: the
    /// case gives the two events one after the other and reads each change
    /// until the final state is there. It counts no change.
    @Test("a commit of a dirty file reaches the final state: HEAD and the branch changed, the file is clean")
    func aCommitReachesTheFinalState() async throws {
        let watch = try GivenWatch()
        try watch.repository.write("edited\n", to: Self.trackedFile)
        await watch.graph.changes.rescan()
        var iterator = try await watch.subscribed()

        try watch.repository.commit(message: "fourth")
        watch.event(at: ".git/index")
        watch.event(at: ".git/refs/heads/\(TemporaryGitRepository.defaultBranch)")
        var changed: Set<String> = []
        var removed: Set<String> = []
        var last: [String: Any] = [:]
        let finalChanged: Set = [Self.branchID(TemporaryGitRepository.defaultBranch), "head"]
        let finalRemoved: Set = ["status:\(Self.trackedFile)"]
        while !(finalChanged.isSubset(of: changed) && finalRemoved.isSubset(of: removed)) {
            last = try await Self.nextChange(of: &iterator)
            changed.formUnion(Self.ids(of: last)[1])
            removed.formUnion(Self.ids(of: last)[2])
        }

        #expect(try await GraphQLReply.cursor(of: watch.graph) == last["cursor"] as? String)
    }

    @Test("a first read that fails gives a baseline of nothing: the next read records each id as added")
    func aFailedFirstReadRecordsAgainstAnEmptyState() async throws {
        let repository = try GitTestHistory.makeThreeCommits().repository
        let hasFailed = Mutex(false)
        let service = GivenFolderEvents()
        let graph = GitGraph(
            context: GitContext(root: repository.workDirectory),
            folderWatch: .watcher(FolderWatcher(events: service, clock: GivenClock())),
            readState: { location in
                if hasFailed.withLock({ failed in defer { failed = true }; return !failed }) {
                    throw LibGit2Error(code: -1, message: "git is in the middle of a write")
                }
                return try GitRepositoryState.read(location: location)
            })
        let cursor = try await GraphQLReply.cursor(of: graph)
        var iterator = try await graph.subscribe(
            query: Self.subscription, variables: ["after": .string(cursor)], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        service.give(changeAt: repository.workDirectory.appendingPathComponent(".git/index"))
        let change = try await Self.nextChange(of: &iterator)

        #expect(
            Self.ids(of: change)
                == [
                    [Self.branchID(GitTestHistory.featureBranch), Self.branchID(TemporaryGitRepository.defaultBranch)],
                    ["head"], [],
                ])
    }

    @Test("a checkout of another branch changes HEAD only")
    func aCheckoutChangesHead() async throws {
        let watch = try GivenWatch()
        try watch.repository.createBranch(named: Self.topicBranch)
        await watch.graph.changes.rescan()
        var iterator = try await watch.subscribed()

        try watch.repository.pointHead(atBranch: Self.topicBranch)
        watch.event(at: ".git/HEAD")
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [[], ["head"], []])
    }

    @Test("a deleted branch is one removed id")
    func aDeletedBranchIsRemoved() async throws {
        let watch = try GivenWatch()
        try watch.repository.createBranch(named: Self.topicBranch)
        await watch.graph.changes.rescan()
        var iterator = try await watch.subscribed()

        try watch.repository.deleteBranch(named: Self.topicBranch)
        watch.event(at: ".git/refs/heads/\(Self.topicBranch)")
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [[], [], [Self.branchID(Self.topicBranch)]])
    }

    @Test("an edit of a clean file is one added id: status:<path>")
    func aWorkTreeEditIsOneAddedStatus() async throws {
        let watch = try GivenWatch()
        var iterator = try await watch.subscribed()

        try watch.repository.write("edited\n", to: Self.trackedFile)
        watch.event(at: Self.trackedFile)
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [["status:\(Self.trackedFile)"], [], []])
    }

    @Test("a second edit of a file that is not clean is one changed id")
    func aSecondEditIsChanged() async throws {
        let watch = try GivenWatch()
        try watch.repository.write("edited\n", to: Self.trackedFile)
        await watch.graph.changes.rescan()
        var iterator = try await watch.subscribed()

        try watch.repository.write("edited again, longer\n", to: Self.trackedFile)
        watch.event(at: Self.trackedFile)
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [[], ["status:\(Self.trackedFile)"], []])
    }

    @Test("a file that is clean again is one removed id")
    func aCleanFileIsRemoved() async throws {
        let watch = try GivenWatch()
        let original = try String(
            contentsOf: watch.repository.workDirectory.appendingPathComponent(Self.trackedFile), encoding: .utf8)
        try watch.repository.write("edited\n", to: Self.trackedFile)
        await watch.graph.changes.rescan()
        var iterator = try await watch.subscribed()

        try watch.repository.write(original, to: Self.trackedFile)
        watch.event(at: Self.trackedFile)
        let change = try await Self.nextChange(of: &iterator)

        #expect(Self.ids(of: change) == [[], [], ["status:\(Self.trackedFile)"]])
    }

    @Test("an event with no difference records no change: the cursor stays")
    func noDifferenceGivesNoChange() async throws {
        let watch = try GivenWatch()
        let cursor = try await GraphQLReply.cursor(of: watch.graph)

        watch.event(at: ".git/index")
        await watch.graph.changes.rescan()

        #expect(try await GraphQLReply.cursor(of: watch.graph) == cursor)
    }

    // MARK: - The cursor

    @Test("a change gives the cursor that resumes after it")
    func aChangeGivesItsCursor() async throws {
        let watch = try GivenWatch()
        let first = try await GraphQLReply.cursor(of: watch.graph)
        try watch.repository.createBranch(named: Self.topicBranch)
        await watch.graph.changes.rescan()
        try watch.repository.createBranch(named: Self.otherBranch)
        await watch.graph.changes.rescan()
        var all = try await watch.graph.subscribe(
            query: Self.subscription, variables: ["after": .string(first)], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let resume = try #require(try await Self.nextChange(of: &all)["cursor"] as? String)

        var resumed = try await watch.graph.subscribe(
            query: Self.subscription, variables: ["after": .string(resume)], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let change = try await Self.nextChange(of: &resumed)

        #expect(change["added"] as? [String] == [Self.branchID(Self.otherBranch)])
    }

    @Test("a cursor of another feed ends the subscription with RESYNC_REQUIRED")
    func aForeignCursorNeedsAResync() async throws {
        let other = try await GraphQLReply.cursor(of: GivenWatch().graph)
        let watch = try GivenWatch()

        var iterator = try await watch.graph.subscribe(
            query: Self.subscription, variables: ["after": .string(other)], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let response = try #require(try await iterator.next())

        #expect(try GraphQLReply(json: response).codes == ["RESYNC_REQUIRED"])
    }

    // MARK: - The watch

    @Test("the feed watches the work folder with the folder watcher that the host gives")
    func theHostWatcherIsUsed() async throws {
        let watch = try GivenWatch()

        _ = try await GraphQLReply.cursor(of: watch.graph)

        #expect(
            watch.service.startedPaths.flatMap { $0 }
                == [FolderWatcher.eventPath(of: watch.repository.workDirectory)])
    }

    @Test("the feed of a linked work tree also watches the folder of the shared repository data")
    func aLinkedWorkTreeWatchesTheSharedFolder() async throws {
        let service = GivenFolderEvents()
        let repository = try GitTestHistory.makeThreeCommits().repository
        let linked = try repository.addLinkedWorkTree(named: Self.topicBranch)
        let graph = GitGraph(
            root: linked, folderWatch: .watcher(FolderWatcher(events: service, clock: GivenClock())))

        _ = try await GraphQLReply.cursor(of: graph)

        let watched = Set(service.startedPaths.flatMap { $0 })
        #expect(
            watched
                == [
                    FolderWatcher.eventPath(of: linked),
                    FolderWatcher.eventPath(of: repository.workDirectory.appendingPathComponent(".git")),
                ])
    }

    @Test("the capability gives the folder watcher to its endpoint")
    func theCapabilityGivesTheWatcher() async throws {
        let service = GivenFolderEvents()
        let repository = try GitTestHistory.makeThreeCommits().repository
        let registry = try MultiTool.Builder(mode: .open)
            .withGit(
                root: repository.workDirectory,
                folderWatch: .watcher(FolderWatcher(events: service, clock: GivenClock()))
            )
            .buildRegistry()
        let endpoint = try #require(registry.graphQLGroups.first { $0.name == "git" }?.endpoint(nil))

        _ = try await GraphQLReply.cursor(of: endpoint)

        #expect(service.startedPaths.count == 1)
    }

    @Test("a watch whose stream ends makes the feed refuse with WATCH_ENDED")
    func aWatchThatEndsRefuses() async throws {
        let watch = try GivenWatch()
        _ = try await GraphQLReply.cursor(of: watch.graph)

        await watch.watcher.stop()
        while await watch.graph.changes.isWatchingTheDisk {
            await Task.yield()
        }
        let reply = try await GraphQLReply.run("{ cursor }", on: watch.graph)

        #expect(reply.codes == [GitGraphError.Code.watchEnded.rawValue])
    }

    @Test("a watch that cannot start ends each changes subscription with WATCH_NOT_STARTED, and goes to the log")
    func aWatchThatCannotStartEndsTheFeed() async throws {
        let service = GivenFolderEvents()
        service.refuseStarts()
        let watch = try GivenWatch(service: service)

        let (records, codes) = try await TelemetryCapture.run(forbidding: []) { context in
            var iterator = try await watch.graph.subscribe(
                query: Self.subscription, variables: [:], operationName: nil, viewer: nil
            ).makeAsyncIterator()
            let response = try #require(try await iterator.next())
            return (LogReadback.records(.gitWatchNotStarted, in: context), try GraphQLReply(json: response).codes)
        }

        #expect(codes == ["WATCH_NOT_STARTED"])
        #expect(records.map(\.level) == [.error])
    }

    // MARK: - No feed

    @Test("with no folder watcher, cursor refuses with NO_CHANGE_FEED and starts no stream")
    func noWatcherGivesNoCursor() async throws {
        let repository = try GitTestHistory.makeThreeCommits().repository
        let graph = GitCapability(root: repository.workDirectory).graph

        let reply = try await GraphQLReply.run("{ cursor }", on: graph)

        #expect(reply.codes == [GitGraphError.Code.noChangeFeed.rawValue])
        #expect(await !graph.changes.isWatchingTheDisk)
    }

    @Test("with no folder watcher, the changes subscription ends with NO_CHANGE_FEED")
    func noWatcherGivesNoSubscription() async throws {
        let repository = try GitTestHistory.makeThreeCommits().repository
        let graph = GitGraph(root: repository.workDirectory)

        var iterator = try await graph.subscribe(
            query: Self.subscription, variables: [:], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let response = try #require(try await iterator.next())

        #expect(try GraphQLReply(json: response).codes == [GitGraphError.Code.noChangeFeed.rawValue])
    }

    @Test("a folder in no repository gives GIT_FAILED at cursor, also with a folder watcher")
    func noRepositoryGivesGitFailed() async throws {
        let service = GivenFolderEvents()
        let graph = GitGraph(
            root: TestSupport.makeTemporaryDirectory(named: "GitGraphChangesTests"),
            folderWatch: .watcher(FolderWatcher(events: service, clock: GivenClock())))

        let reply = try await GraphQLReply.run("{ cursor }", on: graph)

        #expect(reply.codes == [GitGraphError.Code.gitFailed.rawValue])
        #expect(service.startedPaths.isEmpty)
    }
}
