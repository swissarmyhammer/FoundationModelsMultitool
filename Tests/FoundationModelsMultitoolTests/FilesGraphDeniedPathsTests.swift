// `FilesGraphDeniedPathsTests` — the denied paths of a host, seen through the
// `files` GraphQL endpoint and its change feed.
//
// Each field and each mutation that takes a denied path refuses it with the
// code `PATH_DENIED`. The tree, the searches and the diffs give no denied
// path, and the change feed gives no change of one. The verbs are in
// `FilesDeniedPathsTests`.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

extension FilesGraphTests.Setup {
    /// Makes the endpoint over the fixture of the denied paths, with no watch
    /// of the disk.
    ///
    /// - Parameter fixture: The fixture.
    init(denying fixture: DeniedPathsFixture) {
        root = fixture.root
        context = fixture.context(allowSymlinks: false)
        graph = FilesGraph(context: context, folderWatch: .none)
    }
}

/// Tests for the denied paths of ``FilesGraph``.
@Suite("FilesGraphDeniedPathsTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphDeniedPathsTests {

    /// The code of a denied path.
    private static let deniedCode = "PATH_DENIED"

    /// The text that each change of a file in a case writes.
    private static let changedText = "changed\n"

    /// A document of each field and each mutation, with a denied path.
    static let deniedDocuments = [
        #"{ file(id: "secrets/addresses.json") { path } }"#,
        #"{ file(id: "vault/key.txt") { text } }"#,
        #"{ files(path: "vault") { items { path } } }"#,
        #"{ diff(path: "secrets/addresses.json") { path } }"#,
        #"{ glob(pattern: "*.txt", path: "vault") { files } }"#,
        #"{ grep(pattern: "needle", path: "secrets/addresses.json") { files } }"#,
        #"{ search(query: "needle", path: "vault") { items { path } } }"#,
        #"mutation { addFile(input: { id: "vault/new.txt", content: "x" }) { id } }"#,
        #"mutation { updateFile(input: { id: "secrets/addresses.json", content: "x" }) { id } }"#,
        #"mutation { removeFile(input: { path: "secrets/addresses.json" }) { id } }"#,
        #"mutation { trashFile(input: { id: "vault/key.txt" }) { id } }"#,
        #"mutation { trashFile(input: { id: "secrets", recursive: true }) { id } }"#,
        #"mutation { addFolder(input: { path: "vault/new" }) { path } }"#,
        #"mutation { removeFolder(input: { path: "vault", recursive: true }) { path } }"#,
        #"mutation { removeFolder(input: { path: "secrets", recursive: true }) { path } }"#,
        ##"mutation { patchFiles(input: { patch: "*** Begin Patch\n*** Add File: vault/new.txt\n+x\n*** End Patch\n" }) { status } }"##,
    ]

    /// Makes the endpoint over a new fixture.
    ///
    /// - Returns: The fixture and the endpoint.
    private static func setup() throws -> (DeniedPathsFixture, FilesGraphTests.Setup) {
        let fixture = try DeniedPathsFixture(named: "FilesGraphDeniedPathsTests")
        return (fixture, FilesGraphTests.Setup(denying: fixture))
    }

    @Test("each field and each mutation refuses a denied path with PATH_DENIED", arguments: deniedDocuments)
    func eachFieldRefuses(_ document: String) async throws {
        let (_, setup) = try Self.setup()
        let reply = try await setup.run(document)
        #expect(reply.codes == [Self.deniedCode], "errors: \(reply.messages)")
    }

    @Test("a mutation leaves the denied file as it was")
    func aMutationLeavesTheDeniedFile() async throws {
        let (_, setup) = try Self.setup()
        _ = try await setup.run(#"mutation { updateFile(input: { id: "secrets/addresses.json", content: "x" }) { id } }"#)
        #expect(setup.text(of: DeniedPathsFixture.deniedFile) == DeniedPathsFixture.text)
    }

    @Test("the file next to the denied file is open")
    func theNeighborIsOpen() async throws {
        let (_, setup) = try Self.setup()
        let reply = try await setup.run(#"{ file(id: "secrets/addresses.json.bak") { text } }"#)
        #expect(try reply.object("file")["text"] as? String == DeniedPathsFixture.text)
    }

    @Test("the tree gives no denied path")
    func theTreeGivesNoDeniedPath() async throws {
        let (_, setup) = try Self.setup()
        let paths = try await setup.treePaths()
        #expect(
            paths.sorted()
                == [DeniedPathsFixture.openFile, DeniedPathsFixture.secretsFolder, DeniedPathsFixture.neighborFile]
                .sorted())
    }

    @Test("glob names the denied paths that it skipped, with the reason denied")
    func globNamesTheDeniedPaths() async throws {
        let (_, setup) = try Self.setup()
        let reply = try await setup.run(#"{ glob(pattern: "*.txt") { files skipped { count files { file reason } } } }"#)
        let skipped = try #require(try reply.object("glob")["skipped"] as? [String: Any], "errors: \(reply.messages)")
        let files = try #require(skipped["files"] as? [[String: String]])
        #expect(files == [["file": DeniedPathsFixture.deniedFolder, "reason": DeniedPathsFixture.deniedReason]])
    }

    @Test("grep names the denied paths that it skipped, with the reason denied")
    func grepNamesTheDeniedPaths() async throws {
        let (_, setup) = try Self.setup()
        let reply = try await setup.run(#"{ grep(pattern: "needle") { skipped { files { file reason } } } }"#)
        let skipped = try #require(try reply.object("grep")["skipped"] as? [String: Any], "errors: \(reply.messages)")
        let files = try #require(skipped["files"] as? [[String: String]])
        #expect(
            files.compactMap { $0["file"] }.sorted() == [DeniedPathsFixture.deniedFile, DeniedPathsFixture.deniedFolder])
    }

    @Test("the message of PATH_DENIED says one time that the host denies the path")
    func theMessageSaysItOneTime() async throws {
        let (_, setup) = try Self.setup()
        let reply = try await setup.run(#"{ file(id: "secrets/addresses.json") { path } }"#)
        let message = try #require(reply.messages.first)
        #expect(message.components(separatedBy: PathGuard.deniedDescription).count == 2, "the message was: \(message)")
    }

    // MARK: The change feed

    @Test("a change of a denied path gives no change in the feed: the cursor stays")
    func aDeniedChangeGivesNoChange() async throws {
        let (fixture, setup) = try Self.setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try Data(Self.changedText.utf8).write(to: URL(fileURLWithPath: fixture.absolutePath(DeniedPathsFixture.deniedFile)))
        try setup.write(DeniedPathsFixture.deniedFolder + "/new.txt")

        await setup.graph.changes.rescan()

        #expect(try await GraphQLReply.cursor(of: setup.graph) == cursor)
    }

    @Test("a change beside a denied change gives only the open path")
    func aChangeBesideADeniedChangeGivesOnlyTheOpenPath() async throws {
        let (_, setup) = try Self.setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        try setup.write(DeniedPathsFixture.deniedFolder + "/new.txt")
        try setup.write("open.txt")
        await setup.graph.changes.rescan()

        var iterator = try await FilesGraphChangesTests.subscribe(to: setup.graph, after: cursor).makeAsyncIterator()
        let change = try await FilesGraphChangesTests.nextChange(of: &iterator)

        #expect([change["added"], change["changed"], change["removed"]] as? [[String]] == [["open.txt"], [], []])
    }

    // MARK: The diffs

    @Test("the diffs give no denied file")
    func theDiffsGiveNoDeniedFile() async throws {
        let repository = try TemporaryGitRepository()
        let fixture = try DeniedPathsFixture(in: TestSupport.canonicalDirectory(repository.workDirectory))
        try repository.commit(message: "first")
        try repository.write(Self.changedText, to: DeniedPathsFixture.deniedFile)
        try repository.write(Self.changedText, to: DeniedPathsFixture.fileInDeniedFolder)
        try repository.write(Self.changedText, to: DeniedPathsFixture.openFile)

        let reply = try await FilesGraphTests.Setup(denying: fixture).run("{ diffs { path } }")

        #expect(try reply.list("diffs").compactMap { $0["path"] as? String } == [DeniedPathsFixture.openFile])
    }

    @Test("the diffs give a symlink to an open file, and no symlink to the denied file")
    func theDiffsGiveNoLinkToTheDeniedFile() async throws {
        let repository = try TemporaryGitRepository()
        let fixture = try DeniedPathsFixture(in: TestSupport.canonicalDirectory(repository.workDirectory))
        try repository.commit(message: "first")
        try fixture.link("leak.json", to: DeniedPathsFixture.deniedFile)
        try fixture.link("open-link.txt", to: DeniedPathsFixture.openFile)

        let reply = try await FilesGraphTests.Setup(denying: fixture).run("{ diffs { path } }")

        #expect(try reply.list("diffs").compactMap { $0["path"] as? String } == ["open-link.txt"])
    }

    @Test("diff of a staged rename from the denied file refuses it with PATH_DENIED")
    func theDiffOfARenameFromTheDeniedFileRefuses() async throws {
        let repository = try TemporaryGitRepository()
        let fixture = try DeniedPathsFixture(in: TestSupport.canonicalDirectory(repository.workDirectory))
        try repository.commit(message: "first")
        try repository.stageRename(from: DeniedPathsFixture.deniedFile, to: "renamed.json")

        let reply = try await FilesGraphTests.Setup(denying: fixture).run(#"{ diff(path: "renamed.json") { diff } }"#)

        #expect(reply.codes == [Self.deniedCode], "errors: \(reply.messages)")
    }
}
