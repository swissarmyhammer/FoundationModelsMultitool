// `FolderWatchEndTests` — the end of the watch of the disk that a `files` or a
// `git` call starts.
//
// A `cursor` or a `changes` call of the group `files` starts a watch of the
// session folder with the folder watcher of the host, and the same call of the
// group `git` starts a watch of the repository. The host has ONE watcher for
// the process, so a watch that stays after its session is a watch for the life
// of the process. Each case ends the session in one of the ways a host does,
// and then reads the watched folders of the watcher itself
// (`FolderWatcher.states`).
//
// No case reads a clock. The close of a registry stops each watch before it
// returns, so a case reads the states at once. A release stops the watch when
// the last task of the feed lets it go, so a case waits for the states of the
// watcher (`FolderWatcher.stateChanges()`).

import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the end of the watches of the disk of a session.
@Suite("FolderWatchEndTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FolderWatchEndTests {

    /// The document of a model that reads the cursor of the files.
    private static let filesCursorQuery = "{ files { cursor } }"

    /// The subscription to the changes of an endpoint, from now on.
    private static let changesSubscription = "subscription { changes { cursor } }"

    /// The code of a call on a closed endpoint.
    private static let closedCodes = [ComposedGraphQLEndpointClosed.closedCode]

    /// A folder watcher with a fake FSEvents service: the one watcher of the
    /// host of a case.
    ///
    /// - Returns: The watcher.
    private static func makeWatcher() -> FolderWatcher {
        FolderWatcher(events: GivenFolderEvents(), clock: GivenClock())
    }

    /// A registry with the files capability over a new session folder, which
    /// watches with a watcher.
    ///
    /// - Parameter watcher: The folder watcher of the host.
    /// - Returns: The registry.
    /// - Throws: An error of the build of the registry.
    private static func filesRegistry(watchingWith watcher: FolderWatcher) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .withFiles(root: FilesGraphTests.Setup().root, folderWatch: .watcher(watcher))
            .buildRegistry()
    }

    /// Reads the cursor of the files with the `graphql` tool of a mount, as
    /// the model of a root session does: the group `files` is a group of the
    /// session folder, so the call has a session.
    ///
    /// - Parameter tools: The session tools of the mount.
    /// - Throws: An issue when the mount has no `graphql` tool, or an error of
    ///   the call.
    private static func readFilesCursor(with tools: [any Tool]) async throws {
        let tool = try #require(tools.compactMap { tool in tool as? UnifiedGraphQLTool }.first)
        _ = try await asRootModel {
            try await tool.call(arguments: GraphQLArguments(query: filesCursorQuery))
        }
    }

    /// The endpoint of one group of a registry, for a call with no session.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - registry: The registry.
    /// - Returns: The endpoint.
    /// - Throws: An issue when the registry has no group of the name.
    private static func endpoint(
        ofGroup name: String, in registry: MultiTool.Registry
    ) throws -> any GraphQLEndpoint {
        try #require(registry.graphQLGroups.first { group in group.name == name }).endpoint(nil)
    }

    /// A registry with the git capability over a new repository, which watches
    /// with a watcher.
    private struct GitSession {
        /// The repository, which the case holds to its end.
        let repository: TemporaryGitRepository

        /// The registry.
        let registry: MultiTool.Registry

        /// Makes the repository and the registry.
        ///
        /// - Parameter watcher: The folder watcher of the host.
        /// - Throws: An error of the repository, or of the build of the
        ///   registry.
        init(watchingWith watcher: FolderWatcher) throws {
            repository = try GitTestHistory.makeThreeCommits().repository
            registry = try MultiTool.Builder(mode: .open)
                .withGit(root: repository.workDirectory, folderWatch: .watcher(watcher))
                .buildRegistry()
        }

        /// The endpoint of the group `git`.
        ///
        /// - Returns: The endpoint.
        /// - Throws: An issue when the registry has no group `git`.
        func endpoint() throws -> any GraphQLEndpoint {
            try FolderWatchEndTests.endpoint(ofGroup: GitGraph.endpointName, in: registry)
        }
    }

    /// Waits until a watcher watches no folder. The wait reads the states of
    /// the watcher, and it has no time limit of its own: the time limit of the
    /// suite ends a case whose watch stays.
    ///
    /// - Parameter watcher: The watcher.
    private static func waitUntilNothingIsWatched(by watcher: FolderWatcher) async {
        for await states in watcher.stateChanges() where states.isEmpty {
            return
        }
    }

    // MARK: - The release

    @Test("a files cursor call of a model starts a watch, and the end of the session releases it")
    func theEndOfASessionEndsTheWatchOfAModelCall() async throws {
        let watcher = Self.makeWatcher()
        do {
            let mounted = try Self.filesRegistry(watchingWith: watcher).makeSessionToolsAndStaging(selection: nil)
            try await Self.readFilesCursor(with: mounted.tools)
            #expect(watcher.states.count == 1)
        }

        await Self.waitUntilNothingIsWatched(by: watcher)

        #expect(watcher.states.isEmpty)
    }

    @Test("a files cursor call on the endpoint of the group starts a watch, and the release of the registry ends it")
    func theReleaseOfARegistryEndsTheWatchOfAnEndpointCall() async throws {
        let watcher = Self.makeWatcher()
        do {
            let registry = try Self.filesRegistry(watchingWith: watcher)
            _ = try await GraphQLReply.cursor(of: try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry))
            #expect(watcher.states.count == 1)
        }

        await Self.waitUntilNothingIsWatched(by: watcher)

        #expect(watcher.states.isEmpty)
    }

    @Test("the release of a registry ends the watch of the repository of a git cursor call")
    func theReleaseOfARegistryEndsTheWatchOfTheRepository() async throws {
        let watcher = Self.makeWatcher()
        do {
            let session = try GitSession(watchingWith: watcher)
            _ = try await GraphQLReply.cursor(of: try session.endpoint())
            #expect(watcher.states.count == 1)
        }

        await Self.waitUntilNothingIsWatched(by: watcher)

        #expect(watcher.states.isEmpty)
    }

    /// The owner of the watch is the endpoint of the group, and the registry
    /// holds the group. A host that keeps the registry after it let the tools
    /// of the session go keeps the watch: only the close ends it.
    @Test("a registry that stays keeps the watch after the release of the session tools")
    func aRegistryThatStaysKeepsTheWatch() async throws {
        let watcher = Self.makeWatcher()
        let registry = try Self.filesRegistry(watchingWith: watcher)
        do {
            let mounted = try registry.makeSessionToolsAndStaging(selection: nil)
            try await Self.readFilesCursor(with: mounted.tools)
        }

        #expect(watcher.states.count == 1)
        await registry.close()
    }

    // MARK: - The close of the files

    @Test("the close of a registry ends the watch of a files cursor call, while the registry and the tools stay")
    func theCloseOfARegistryEndsTheWatch() async throws {
        let watcher = Self.makeWatcher()
        let registry = try Self.filesRegistry(watchingWith: watcher)
        let mounted = try registry.makeSessionToolsAndStaging(selection: nil)
        try await Self.readFilesCursor(with: mounted.tools)

        await registry.close()

        #expect(watcher.states.isEmpty)
        withExtendedLifetime((registry, mounted.tools, mounted.staging)) {}
    }

    @Test("the close of the direct mode copy of a registry ends the watch of the registry")
    func theCloseOfTheDirectModeCopyEndsTheWatch() async throws {
        let watcher = Self.makeWatcher()
        let registry = try Self.filesRegistry(watchingWith: watcher)
        _ = try await GraphQLReply.cursor(of: try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry))

        await registry.directMode().close()

        #expect(watcher.states.isEmpty)
        withExtendedLifetime(registry) {}
    }

    @Test("a second close of a registry does nothing")
    func aSecondCloseDoesNothing() async throws {
        let watcher = Self.makeWatcher()
        let registry = try Self.filesRegistry(watchingWith: watcher)
        _ = try await GraphQLReply.cursor(of: try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry))
        await registry.close()

        await registry.close()

        #expect(watcher.states.isEmpty)
    }

    @Test("the close of a registry ends a running changes subscription of the files")
    func theCloseEndsARunningFilesSubscription() async throws {
        let registry = try Self.filesRegistry(watchingWith: Self.makeWatcher())
        let files = try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry)
        var iterator = try await files.subscribe(
            query: Self.changesSubscription, variables: [:], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        await registry.close()

        #expect(try await iterator.next() == nil)
    }

    @Test("a changes subscription of the files after the close ends with ENDPOINT_CLOSED")
    func aFilesSubscriptionAfterTheCloseIsRefused() async throws {
        let registry = try Self.filesRegistry(watchingWith: Self.makeWatcher())
        let files = try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry)
        _ = try await GraphQLReply.cursor(of: files)
        await registry.close()

        var iterator = try await files.subscribe(
            query: Self.changesSubscription, variables: [:], operationName: nil, viewer: nil
        ).makeAsyncIterator()
        let response = try #require(try await iterator.next())

        #expect(try GraphQLReply(json: response).codes == Self.closedCodes)
    }

    @Test("a files cursor call after the close starts no watch again")
    func aFilesCursorCallAfterTheCloseStartsNoWatch() async throws {
        let watcher = Self.makeWatcher()
        let registry = try Self.filesRegistry(watchingWith: watcher)
        let files = try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry)
        _ = try await GraphQLReply.cursor(of: files)
        await registry.close()

        _ = try await GraphQLReply.cursor(of: files)

        #expect(watcher.states.isEmpty)
    }

    @Test("a files cursor call on a registry that closed before its first call starts no stream")
    func aFilesCursorCallOnAClosedRegistryStartsNoStream() async throws {
        let service = GivenFolderEvents()
        let registry = try Self.filesRegistry(
            watchingWith: FolderWatcher(events: service, clock: GivenClock()))
        await registry.close()

        _ = try await GraphQLReply.cursor(of: try Self.endpoint(ofGroup: FilesGraph.endpointName, in: registry))

        #expect(service.startedPaths.isEmpty)
    }

    /// The first `cursor` call waits in the start of its stream, which the
    /// gate holds. The close comes then, and the stream starts after it: the
    /// start finds the closed feed, and stops its own watch.
    @Test("a close during the start of the watch of the files leaves no watch")
    func aCloseDuringTheStartLeavesNoWatch() async throws {
        let gate = FolderWatchTestSupport.TestGate()
        let watcher = FolderWatcher(events: QuietFolderEvents(holdingFirstStartWith: gate), clock: GivenClock())
        let graph = FilesGraph(context: FilesGraphTests.Setup().context, folderWatch: .watcher(watcher))
        let firstCall = Task { _ = await graph.changes.readyLog }
        await gate.waitForArrival()

        await graph.close()
        gate.release()
        await firstCall.value

        #expect(watcher.states.isEmpty)
    }

    // MARK: - The close of git

    @Test("the close of a registry ends the watch of the repository of a git cursor call")
    func theCloseOfARegistryEndsTheWatchOfTheRepository() async throws {
        let watcher = Self.makeWatcher()
        let session = try GitSession(watchingWith: watcher)
        _ = try await GraphQLReply.cursor(of: try session.endpoint())

        await session.registry.close()

        #expect(watcher.states.isEmpty)
    }

    @Test("the close of a registry ends a running changes subscription of git")
    func theCloseEndsARunningGitSubscription() async throws {
        let session = try GitSession(watchingWith: Self.makeWatcher())
        var iterator = try await session.endpoint().subscribe(
            query: Self.changesSubscription, variables: [:], operationName: nil, viewer: nil
        ).makeAsyncIterator()

        await session.registry.close()

        #expect(try await iterator.next() == nil)
    }

    @Test("a git cursor call after the close gives ENDPOINT_CLOSED, and not WATCH_ENDED")
    func aGitCursorCallAfterTheCloseIsRefused() async throws {
        let session = try GitSession(watchingWith: Self.makeWatcher())
        let git = try session.endpoint()
        _ = try await GraphQLReply.cursor(of: git)
        await session.registry.close()

        let reply = try await GraphQLReply.run("{ cursor }", on: git)

        #expect(reply.codes == Self.closedCodes)
    }

    @Test("a git cursor call on a registry that closed before its first call starts no stream")
    func aGitCursorCallOnAClosedRegistryStartsNoStream() async throws {
        let service = GivenFolderEvents()
        let session = try GitSession(watchingWith: FolderWatcher(events: service, clock: GivenClock()))
        await session.registry.close()

        _ = try await GraphQLReply.run("{ cursor }", on: try session.endpoint())

        #expect(service.startedPaths.isEmpty)
    }
}
