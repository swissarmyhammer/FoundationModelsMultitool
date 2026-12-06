// `FilesGraphMutationTests` — the behavioral suite of the mutations of the
// `files` GraphQL endpoint (D251 (i)): each mutation does the work of one
// write verb of `tools.files`, over the same file context.
//
// Each case uses its own temporary session folder. The endpoint of a case
// starts no watch of the disk: a mutation reads the tree again before it
// gives its response, so no case waits for an event of the system.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the mutations of ``FilesGraph``.
@Suite("FilesGraphMutationTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphMutationTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// The text of each file that a case writes.
    private static let text = "hello\n"

    /// The document that writes `a.md` with `addFile`.
    private static let addFile = ##"mutation { addFile(input: { path: "a.md", content: "# A\n" }) { id kind text } }"##

    // MARK: - addFile

    @Test("addFile writes the full content of the file, as the write verb does")
    func addFileWritesTheFile() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.addFile)

        #expect(setup.text(of: "a.md") == "# A\n")
    }

    @Test("addFile gives the file that it wrote")
    func addFileGivesTheFile() async throws {
        let file = try await Setup().run(Self.addFile).object("addFile")

        #expect([file["id"], file["kind"], file["text"]] as? [String] == ["a.md", "FILE", "# A\n"])
    }

    @Test("addFile replaces the whole content of a file that is there")
    func addFileReplacesAFile() async throws {
        let setup = Setup()
        try setup.write("a.md", text: "old text\n")

        _ = try await setup.run(Self.addFile)

        #expect(setup.text(of: "a.md") == "# A\n")
    }

    @Test(
        "addFile takes the names of the write verb and the catalog as aliases",
        arguments: ["createFile", "writeFile", "write"])
    func addFileTakesItsAliases(alias: String) async throws {
        let reply = try await Setup().run(#"mutation { \#(alias)(input: { path: "a.md", content: "x" }) { id } }"#)

        #expect(reply.rewrote(alias, to: "addFile"), "rewrites: \(reply.rewrites)")
    }

    @Test("addFile takes file, an alias of path in the write verb, for path")
    func addFileTakesThePathAliasOfTheVerb() async throws {
        let setup = Setup()

        _ = try await setup.run(#"mutation { addFile(input: { file: "b.md", content: "x" }) { id } }"#)

        #expect(setup.text(of: "b.md") == "x")
    }

    @Test("addFile in a folder that is not there gives INVALID_FILE with the correction of the write verb")
    func addFileInAnAbsentFolderIsInvalid() async throws {
        let reply = try await Setup().run(
            #"mutation { addFile(input: { path: "Missing/a.md", content: "x" }) { id } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    // MARK: - updateFile

    @Test("updateFile replaces the find text with the replace text, as the edit verb does")
    func updateFileEditsTheFile() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let file = try await setup.run(
            #"mutation { updateFile(input: { path: "a.txt", find: ["hello"], replace: ["bye"] }) { text } }"#
        ).object("updateFile")

        #expect(file["text"] as? String == "bye\n")
    }

    @Test("updateFile takes the names of the edit verb and the catalog as aliases", arguments: ["editFile", "edit"])
    func updateFileTakesItsAliases(alias: String) async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let reply = try await setup.run(
            #"mutation { \#(alias)(input: { path: "a.txt", find: ["hello"], replace: ["bye"] }) { id } }"#)

        #expect(reply.rewrote(alias, to: "updateFile"), "rewrites: \(reply.rewrites)")
    }

    @Test("updateFile whose find text is not in the file gives INVALID_FILE and changes nothing")
    func updateFileThatDoesNotApplyIsInvalid() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let reply = try await setup.run(
            #"mutation { updateFile(input: { path: "a.txt", find: ["absent words"], replace: ["bye"] }) { id } }"#)

        #expect(reply.codes == ["INVALID_FILE"] && setup.text(of: "a.txt") == Self.text)
    }

    @Test("updateFile of a path where there is no file gives NOT_FOUND")
    func updateFileOfAnAbsentFileIsNotFound() async throws {
        let reply = try await Setup().run(
            #"mutation { updateFile(input: { path: "absent.txt", find: ["a"], replace: ["b"] }) { id } }"#)

        #expect(reply.codes == ["NOT_FOUND"])
    }

    // MARK: - removeFile

    /// The document that removes `a.txt` with `removeFile`.
    private static let removeFile = #"mutation { removeFile(input: { path: "a.txt" }) { id file { id } } }"#

    @Test("removeFile deletes the file, as the delete verb does")
    func removeFileDeletesTheFile() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        _ = try await setup.run(Self.removeFile)

        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("a.txt").path))
    }

    @Test("removeFile gives the id of the file, and no file after the remove")
    func removeFileGivesTheIdAndNoFile() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let payload = try await setup.run(Self.removeFile).object("removeFile")

        #expect(payload["id"] as? String == "a.txt" && payload["file"] is NSNull)
    }

    @Test(
        "removeFile takes the names of the delete verb and the catalog as aliases", arguments: ["deleteFile", "delete"])
    func removeFileTakesItsAliases(alias: String) async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let reply = try await setup.run(#"mutation { \#(alias)(input: { path: "a.txt" }) { id } }"#)

        #expect(reply.rewrote(alias, to: "removeFile"), "rewrites: \(reply.rewrites)")
    }

    @Test("removeFile of a path where there is no file gives NOT_FOUND")
    func removeFileOfAnAbsentFileIsNotFound() async throws {
        let reply = try await Setup().run(Self.removeFile)

        #expect(reply.codes == ["NOT_FOUND"])
    }

    @Test("removeFile of an empty folder with directory true deletes the folder")
    func removeFileDeletesAnEmptyFolder() async throws {
        let setup = Setup()
        try FileManager.default.createDirectory(
            at: setup.root.appendingPathComponent("Empty"), withIntermediateDirectories: true)

        _ = try await setup.run(#"mutation { removeFile(input: { path: "Empty", directory: true }) { id } }"#)

        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("Empty").path))
    }

    @Test("removeFile of a symlink gives the id of the link and no item after the remove, as delete removes the link")
    func removeFileOfASymlinkGivesTheLink() async throws {
        let setup = Setup(allowSymlinks: true)
        try setup.write("target.txt", text: Self.text)
        try FileManager.default.createSymbolicLink(
            at: setup.root.appendingPathComponent("link.txt"),
            withDestinationURL: setup.root.appendingPathComponent("target.txt"))

        let payload = try await setup.run(
            #"mutation { removeFile(input: { path: "link.txt" }) { id file { id } } }"#
        ).object("removeFile")

        #expect(payload["id"] as? String == "link.txt" && payload["file"] is NSNull)
    }

    // MARK: - patchFiles

    /// The document that applies the patch of the `patch` variable.
    private static let patchFiles =
        "mutation($patch: String!) { patchFiles(input: { patch: $patch }) { status files } }"

    /// A patch envelope that adds one file.
    ///
    /// - Parameters:
    ///   - name: The name of the file, relative to the session folder.
    ///   - root: The session folder.
    /// - Returns: The envelope.
    private static func addPatch(_ name: String, in root: URL) -> String {
        "*** Begin Patch\n*** Add File: \(root.appendingPathComponent(name).path)\n+patched\n*** End Patch\n"
    }

    @Test("patchFiles applies the patch envelope, as the patch verb does")
    func patchFilesAppliesThePatch() async throws {
        let setup = Setup()

        _ = try await setup.run(Self.patchFiles, variables: ["patch": .string(Self.addPatch("p.txt", in: setup.root))])

        #expect(setup.text(of: "p.txt") == "patched\n")
    }

    @Test("patchFiles gives the status and one result for each file of the patch")
    func patchFilesGivesTheStatusAndTheFiles() async throws {
        let setup = Setup()

        let payload = try await setup.run(
            Self.patchFiles, variables: ["patch": .string(Self.addPatch("p.txt", in: setup.root))]
        ).object("patchFiles")

        #expect(payload["status"] as? String == "applied" && (payload["files"] as? [Any])?.count == 1)
    }

    @Test("patchFiles takes patch, the name of the patch verb, as an alias")
    func patchFilesTakesItsAlias() async throws {
        let setup = Setup()

        let reply = try await setup.run(
            "mutation($patch: String!) { patch(input: { patch: $patch }) { status } }",
            variables: ["patch": .string(Self.addPatch("p.txt", in: setup.root))])

        #expect(reply.rewrote("patch", to: "patchFiles"), "rewrites: \(reply.rewrites)")
    }

    @Test("patchFiles with an envelope that does not parse gives INVALID_FILE")
    func patchFilesWithABadEnvelopeIsInvalid() async throws {
        let reply = try await Setup().run(Self.patchFiles, variables: ["patch": .string("not a patch")])

        #expect(reply.codes == ["INVALID_FILE"])
    }

    // MARK: - makeDirectory and removeDirectory

    @Test("makeDirectory makes the folder and its absent parents, as the makeDirectory verb does")
    func makeDirectoryMakesTheFolder() async throws {
        let setup = Setup()

        let payload = try await setup.run(
            #"mutation { makeDirectory(input: { path: "One/Two" }) { path created } }"#
        ).object("makeDirectory")

        #expect(payload["path"] as? String == "One/Two" && payload["created"] as? Bool == true)
    }

    @Test("removeDirectory with recursive true removes the folder and the files in it")
    func removeDirectoryRemovesTheTree() async throws {
        let setup = Setup()
        try setup.write("Tree/a.txt")
        try setup.write("Tree/Sub/b.txt")

        let payload = try await setup.run(
            #"mutation { removeDirectory(input: { path: "Tree", recursive: true }) { path removed filesRemoved } }"#
        ).object("removeDirectory")

        #expect(
            [payload["path"] as? String, (payload["removed"] as? Bool).map(String.init),
             (payload["filesRemoved"] as? Int).map(String.init)]
                == ["Tree", "true", "2"])
    }

    @Test("removeDirectory of a folder that is not empty, with no recursive, gives INVALID_FILE")
    func removeDirectoryOfAFullFolderIsInvalid() async throws {
        let setup = Setup()
        try setup.write("Tree/a.txt")

        let reply = try await setup.run(#"mutation { removeDirectory(input: { path: "Tree" }) { removed } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    // MARK: - Who can write

    @Test("a mutation of an external client gives EXTERNAL_CLIENT_READ_ONLY and writes nothing")
    func anExternalClientCannotWrite() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.addFile, viewer: .external())

        #expect(reply.codes == ["EXTERNAL_CLIENT_READ_ONLY"] && setup.text(of: "a.md") == nil)
    }

    @Test("a mutation on a read-only session gives FILE_READ_ONLY and writes nothing")
    func aReadOnlySessionCannotWrite() async throws {
        let setup = Setup(readOnly: true)

        let reply = try await setup.run(Self.addFile)

        #expect(reply.codes == ["FILE_READ_ONLY"] && setup.text(of: "a.md") == nil)
    }

    @Test("a mutation with a path outside the session folder gives PATH_REFUSED")
    func aPathOutsideTheRootIsRefused() async throws {
        let reply = try await Setup().run(#"mutation { addFile(input: { path: "../a.md", content: "x" }) { id } }"#)

        #expect(reply.codes == ["PATH_REFUSED"])
    }

    // MARK: - The change journal and the change feed

    @Test("a write of a mutation goes to the change journal of the session")
    func aWriteGoesToTheJournal() async throws {
        let setup = Setup(recordsChanges: true)

        _ = try await setup.run(Self.addFile)
        let changes = await setup.context.changes.drain().changes

        #expect(changes.map(\.path) == [setup.root.appendingPathComponent("a.md").path])
    }

    @Test("a write of a mutation is in the change feed when the response comes")
    func aWriteIsInTheChangeFeed() async throws {
        let setup = Setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await setup.run(Self.addFile)

        #expect(try await GraphQLReply.cursor(of: setup.graph) != cursor)
    }
}
