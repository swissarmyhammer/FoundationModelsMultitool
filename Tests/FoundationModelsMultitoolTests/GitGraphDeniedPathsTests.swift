// `GitGraphDeniedPathsTests` — the denied paths of a host in the `git`
// GraphQL endpoint.
//
// The source request (card `^n6fen6w`): the endpoint reads the same
// repository as the verbs, so it takes the same `FilesDeniedPaths`. A denied
// path argument gives `PATH_DENIED`, the code of the `files` endpoint. A list
// gives no denied path, and a diff gives no section of a denied path.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the denied paths of the `git` endpoint (card
/// `^n6fen6w`).
@Suite("GitGraphDeniedPathsTests")
struct GitGraphDeniedPathsTests {

    /// The code of a denied path.
    private static let pathDenied = GitGraphError.Code.pathDenied.rawValue

    /// The code of a path that the guard refuses for another reason.
    private static let pathRefused = GitGraphError.Code.pathRefused.rawValue

    // MARK: - A path argument

    /// `blame` of the denied file gives `PATH_DENIED`.
    @Test("blame of the denied file gives PATH_DENIED")
    func blameOfTheDeniedFileGivesPathDenied() async throws {
        let fixture = try GitDeniedPathsFixture()

        let reply = try await GraphQLReply.run(
            "{ blame(path: \"\(GitDeniedPathsFixture.deniedFile)\") { path } }", on: fixture.graph)

        #expect(reply.codes == [Self.pathDenied])
    }

    /// `commits` of the denied file gives `PATH_DENIED`.
    @Test("commits of the denied file gives PATH_DENIED")
    func commitsOfTheDeniedFileGivesPathDenied() async throws {
        let fixture = try GitDeniedPathsFixture()

        let reply = try await GraphQLReply.run(
            "{ commits(path: \"\(GitDeniedPathsFixture.deniedFile)\") { total } }", on: fixture.graph)

        #expect(reply.codes == [Self.pathDenied])
    }

    /// `GitCommit.diff` of the denied file gives `PATH_DENIED`.
    @Test("the diff of a commit at the denied file gives PATH_DENIED")
    func theCommitDiffAtTheDeniedFileGivesPathDenied() async throws {
        let fixture = try GitDeniedPathsFixture()

        let reply = try await GraphQLReply.run(
            "{ commit(ref: \"HEAD\") { diff(path: \"\(GitDeniedPathsFixture.deniedFile)\") } }", on: fixture.graph)

        #expect(reply.codes == [Self.pathDenied])
    }

    /// A `..` part gives `PATH_REFUSED`: the guard refuses it before each
    /// other check.
    @Test("the diff of a commit through a dot-dot part gives PATH_REFUSED")
    func theCommitDiffThroughADotDotPartGivesPathRefused() async throws {
        let fixture = try GitDeniedPathsFixture()
        let path = "\(GitDeniedPathsFixture.secretsFolder)/../\(GitDeniedPathsFixture.deniedFile)"

        let reply = try await GraphQLReply.run("{ commit(ref: \"HEAD\") { diff(path: \"\(path)\") } }", on: fixture.graph)

        #expect(reply.codes == [Self.pathRefused])
    }

    /// A trailing `..` part resolves to its folder before the check, so a
    /// folder in the denied folder, then `..`, gives `PATH_DENIED`.
    @Test("the diff of a commit at a trailing dot-dot part in the denied folder gives PATH_DENIED")
    func theCommitDiffAtATrailingDotDotPartGivesPathDenied() async throws {
        let fixture = try GitDeniedPathsFixture()
        let path = "\(GitDeniedPathsFixture.folderInDeniedFolder)/.."

        let reply = try await GraphQLReply.run("{ commit(ref: \"HEAD\") { diff(path: \"\(path)\") } }", on: fixture.graph)

        #expect(reply.codes == [Self.pathDenied])
    }

    /// The group that the capability mounts in the namespace reads the
    /// same denied paths.
    @Test("the mounted group of the capability gives PATH_DENIED")
    func theMountedGroupGivesPathDenied() async throws {
        let fixture = try GitDeniedPathsFixture()
        let capability = GitCapability(root: fixture.repository.workDirectory, deniedPaths: fixture.deniedPaths)
        let group = try #require(capability.graphQLGroups.first)

        let reply = try await GraphQLReply.run(
            "{ blame(path: \"\(GitDeniedPathsFixture.deniedFile)\") { path } }", on: group.endpoint(nil))

        #expect(reply.codes == [Self.pathDenied])
    }

    /// `diff` with a denied side gives `PATH_DENIED`.
    @Test("diff with the denied file as a side gives PATH_DENIED")
    func diffWithADeniedSideGivesPathDenied() async throws {
        let fixture = try GitDeniedPathsFixture()
        let document =
            "{ diff(left: \"\(GitDeniedPathsFixture.deniedFile)@HEAD\", right: \"\(GitDeniedPathsFixture.openFile)\") "
            + "{ summary { files } } }"

        let reply = try await GraphQLReply.run(document, on: fixture.graph)

        #expect(reply.codes == [Self.pathDenied])
    }

    // MARK: - Lists and patches

    /// `GitCommit.diff` of the whole commit gives no section of a denied
    /// file.
    @Test("the diff of a whole commit gives no content of a denied file")
    func theWholeCommitDiffGivesNoDeniedContent() async throws {
        let fixture = try GitDeniedPathsFixture()

        let commit = try await Self.object("{ commit(ref: \"HEAD\") { diff } }", key: "commit", in: fixture)

        #expect(!GitDeniedPathsFixture.showsDeniedContent(commit["diff"] as? String))
    }

    /// `GitCommit.diff` of the folder that holds the denied file gives the
    /// open neighbor and no section of the denied file.
    @Test("the diff of a commit at the folder of the denied file gives only the open file")
    func theCommitDiffAtTheSecretsFolderGivesOnlyTheOpenFile() async throws {
        let fixture = try GitDeniedPathsFixture()

        let commit = try await Self.object(
            "{ commit(ref: \"HEAD\") { diff(path: \"\(GitDeniedPathsFixture.secretsFolder)\") } }", key: "commit",
            in: fixture)
        let diff = try #require(commit["diff"] as? String)

        #expect(!GitDeniedPathsFixture.showsDeniedContent(diff) && diff.contains(GitDeniedPathsFixture.neighborFile))
    }

    /// `GitCommit.files` names no denied path.
    @Test("the files of a commit name no denied path")
    func theFilesOfACommitNameNoDeniedPath() async throws {
        let fixture = try GitDeniedPathsFixture()

        let commit = try await Self.object(
            "{ commit(ref: \"HEAD\") { files { items { path } } } }", key: "commit", in: fixture)

        #expect(Self.paths(of: commit["files"]) == GitDeniedPathsFixture.openFiles)
    }

    /// `status` names no denied path.
    @Test("the status names no denied path")
    func theStatusNamesNoDeniedPath() async throws {
        let fixture = try GitDeniedPathsFixture()

        let status = try await Self.object("{ status { files { items { path } } } }", key: "status", in: fixture)

        #expect(Self.paths(of: status["files"]) == GitDeniedPathsFixture.openFiles)
    }

    /// A staged rename of the denied file is not in `status`.
    @Test("the status leaves out a staged rename of the denied file")
    func theStatusLeavesOutARenameOfTheDeniedFile() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameOfDeniedFile()

        let status = try await Self.object("{ status { files { items { path } } } }", key: "status", in: fixture)

        #expect(Self.paths(of: status["files"]) == GitDeniedPathsFixture.openFiles)
    }

    // MARK: - Open paths

    /// `blame` of the open neighbor gives its lines.
    @Test("blame of the neighbor of the denied file gives its lines")
    func blameOfTheNeighborRuns() async throws {
        let fixture = try GitDeniedPathsFixture()

        let blame = try await Self.object(
            "{ blame(path: \"\(GitDeniedPathsFixture.neighborFile)\") { path } }", key: "blame", in: fixture)

        #expect(blame["path"] as? String == GitDeniedPathsFixture.neighborFile)
    }

    // MARK: - Helpers

    /// Runs one document that must give no error, and reads one object of
    /// its data.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - key: The response key of the object.
    ///   - fixture: The repository and its denied paths.
    /// - Returns: The object.
    /// - Throws: When the response has an error or no object at the key.
    private static func object(
        _ document: String, key: String, in fixture: GitDeniedPathsFixture
    ) async throws -> [String: Any] {
        let reply = try await GraphQLReply.run(document, on: fixture.graph)
        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        return try reply.object(key)
    }

    /// The paths of the items of a page.
    ///
    /// - Parameter page: The page object.
    /// - Returns: The path of each item.
    private static func paths(of page: Any?) -> [String] {
        ((page as? [String: Any])?["items"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
    }
}
