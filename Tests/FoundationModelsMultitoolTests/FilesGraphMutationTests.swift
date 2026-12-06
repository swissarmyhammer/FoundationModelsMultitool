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

    /// The number of mutations that a case runs at the same time.
    private static let concurrentWriteCount = 16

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

    @Test("addFile of a path that has a file gives FILE_EXISTS and does not replace the file")
    func addFileOfAFileThatIsThereIsRefused() async throws {
        let setup = Setup()
        try setup.write("a.md", text: Self.text)

        let reply = try await setup.run(Self.addFile)

        #expect(reply.codes == ["FILE_EXISTS"] && setup.text(of: "a.md") == Self.text)
    }

    @Test("addFile of a path that has a folder gives FILE_EXISTS, because a folder is an item of the tree")
    func addFileOfAFolderIsRefused() async throws {
        let setup = Setup()
        try setup.makeFolder("a.md")

        let reply = try await setup.run(Self.addFile)

        #expect(reply.codes == ["FILE_EXISTS"])
    }

    /// The write of `addFile` runs here with no check before it, so the file
    /// that is there is one that another writer made after the check.
    @Test("the write of addFile gives FILE_EXISTS for a file that another writer made after the check")
    func theWriteOfAddFileKeepsTheFileOfAnotherWriter() async throws {
        let setup = Setup(recordsChanges: true)
        try setup.write("a.md", text: Self.text)
        let resolver = FilesGraphResolver(context: setup.context)
        let url = try resolver.guardedURL(of: "a.md")

        await #expect(throws: FilesGraphError.fileExists(reason: "A file or a folder is at a.md already.")) {
            try await resolver.writeContent("new", to: "a.md", at: url)
        }

        #expect(setup.text(of: "a.md") == Self.text)
        #expect(await setup.context.changes.drain().changes.isEmpty)
    }

    @Test("the FILE_EXISTS of addFile names a temporary file that stays, with its relative path")
    func theFileExistsErrorNamesATemporaryFileThatStays() async throws {
        let setup = Setup()
        try setup.write("a.md", text: Self.text)
        defer { TestSupport.unlockTemporaryFileLeftovers(in: setup.root) }
        let resolver = FilesGraphResolver(context: setup.context)
        let url = try resolver.guardedURL(of: "a.md")

        let error = await #expect(throws: FilesGraphError.self) {
            try await resolver.writeContent(
                "new", to: "a.md", at: url, steps: .withTakenPathAndTemporaryFileThatStays)
        }

        let temporaryFile = try #require(TestSupport.temporaryFileLeftovers(in: setup.root).first)
        #expect(error?.code == "FILE_EXISTS")
        #expect(error?.message.contains(" A new file that can be incomplete stays at \(temporaryFile). ") == true)
    }

    @Test("addFile calls of one path that run at the same time make the file one time")
    func concurrentAddsOfOnePathMakeOneFile() async throws {
        let setup = Setup()

        let codes = try await withThrowingTaskGroup(of: [String].self) { group in
            for _ in 1...Self.concurrentWriteCount {
                group.addTask { try await setup.run(Self.addFile).codes }
            }
            return try await group.reduce(into: [] as [String]) { codes, replyCodes in codes += replyCodes }
        }

        #expect(codes == Array(repeating: "FILE_EXISTS", count: Self.concurrentWriteCount - 1))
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

    @Test("updateFile finds the line of a hashline anchor, as the edit verb does")
    func updateFileEditsAtAnAnchor() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)
        let anchor = try #require(Hashline.taggedLines(of: Self.text).first)

        let file = try await setup.run(
            #"mutation($a: [String!]) { updateFile(input: { path: "a.txt", find: $a, replace: ["bye"] }) { text } }"#,
            variables: ["a": .array([.string(anchor)])]
        ).object("updateFile")

        #expect(file["text"] as? String == "bye\n")
    }

    /// The document that writes the full content of `a.txt` with `updateFile`.
    private static let updateContent =
        #"mutation { updateFile(input: { path: "a.txt", content: "new\n" }) { id kind text } }"#

    @Test("updateFile with content replaces the whole file, as the edit verb does")
    func updateFileWritesTheFullContent() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        _ = try await setup.run(Self.updateContent)

        #expect(setup.text(of: "a.txt") == "new\n")
    }

    @Test("updateFile with content gives the file after the write")
    func updateFileWithContentGivesTheFile() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let file = try await setup.run(Self.updateContent).object("updateFile")

        #expect([file["id"], file["kind"], file["text"]] as? [String] == ["a.txt", "FILE", "new\n"])
    }

    @Test("updateFile with content of a path where there is no file gives NOT_FOUND and makes no file")
    func updateFileWithContentMakesNoFile() async throws {
        let setup = Setup()

        let reply = try await setup.run(Self.updateContent)

        #expect(reply.codes == ["NOT_FOUND"] && setup.text(of: "a.txt") == nil)
    }

    @Test("updateFile with content of a folder gives INVALID_FILE with the correction of the edit verb")
    func updateFileWithContentOfAFolderIsInvalid() async throws {
        let setup = Setup()
        try setup.makeFolder("a.txt")

        let reply = try await setup.run(Self.updateContent)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    @Test(
        "updateFile with content and an edit parameter gives INVALID_FILE and changes nothing",
        arguments: [#"find: ["hello"], replace: ["bye"]"#, #"replace: ["bye"]"#, "replacesAll: true", "occurrence: 1"])
    func updateFileWithContentAndEditsIsInvalid(edits: String) async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let reply = try await setup.run(
            #"mutation { updateFile(input: { path: "a.txt", content: "new\n", \#(edits) }) { id } }"#)

        #expect(reply.codes == ["INVALID_FILE"] && setup.text(of: "a.txt") == Self.text)
    }

    @Test("updateFile with no content and no edit gives INVALID_FILE, and the message names the two inputs")
    func updateFileWithNoChangeIsInvalid() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let reply = try await setup.run(#"mutation { updateFile(input: { path: "a.txt" }) { id } }"#)

        let message = try #require(reply.messages.first)
        #expect(reply.codes == ["INVALID_FILE"] && message.contains("`content`") && message.contains("`find`"))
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
    private static let removeFile = #"mutation { removeFile(input: { path: "a.txt" }) { id path file { id } } }"#

    @Test("removeFile deletes the file, as the delete verb does")
    func removeFileDeletesTheFile() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        _ = try await setup.run(Self.removeFile)

        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent("a.txt").path))
    }

    @Test("removeFile gives the id and the path of the file, and null for the file that applies after the remove")
    func removeFileGivesTheIdAndThePath() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)

        let payload = try await setup.run(Self.removeFile).object("removeFile")

        #expect(payload["id"] as? String == "a.txt" && payload["path"] as? String == "a.txt")
        #expect(payload["file"] is NSNull)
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

    @Test("removeFile of a symlink gives the id and the path of the link, as the delete verb removes the link")
    func removeFileOfASymlinkGivesTheLink() async throws {
        let setup = Setup(allowSymlinks: true)
        try setup.write("target.txt", text: Self.text)
        try FileManager.default.createSymbolicLink(
            at: setup.root.appendingPathComponent("link.txt"),
            withDestinationURL: setup.root.appendingPathComponent("target.txt"))

        let payload = try await setup.run(
            #"mutation { removeFile(input: { path: "link.txt" }) { id path } }"#
        ).object("removeFile")

        #expect(payload as? [String: String] == ["id": "link.txt", "path": "link.txt"])
    }

    // MARK: - patchFiles

    @Test("an applied patchFiles gives a warning with the relative path of an old file that it cannot delete")
    func patchFilesWarnsAboutAnOldFileThatStays() async throws {
        let setup = Setup()
        try setup.write("a.txt", text: Self.text)
        defer { TestSupport.unlockTemporaryFileLeftovers(in: setup.root) }
        let context = FilesGraphContext(changes: setup.graph.changes, viewer: nil)

        let payload = try await FilesGraphResolver(context: setup.context).applyPatch(
            "*** Begin Patch\n*** Delete File: a.txt\n*** End Patch\n", in: context, steps: .withKeptFilesThatStay)

        #expect(payload.status == "applied")
        let kept = try #require(TestSupport.temporaryFileLeftovers(in: setup.root).first)
        let warnings = await context.warnings.list.map(\.message)
        #expect(warnings.count == 1 && warnings.first?.hasSuffix(" The original of a.txt is at \(kept).") == true)
    }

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

    /// A patch envelope over the files of ``makePatchSetup()`` that has the
    /// four types of section.
    ///
    /// - Parameter root: The session folder.
    /// - Returns: The envelope.
    private static func patchOfEachType(in root: URL) -> String {
        envelope(
            """
            *** Add File: \(root.path)/added.txt
            +added
            *** Update File: \(root.path)/changed.txt
            *** Find:
            old
            *** Replace:
            new
            *** Delete File: \(root.path)/gone.txt
            *** Update File: \(root.path)/from.txt
            *** Move to: \(root.path)/Sub/to.txt
            """)
    }

    /// Puts the sections of a patch in an envelope.
    ///
    /// - Parameter sections: The sections.
    /// - Returns: The envelope.
    private static func envelope(_ sections: String) -> String {
        "*** Begin Patch\n\(sections)\n*** End Patch\n"
    }

    /// The text of each file that ``makePatchSetup()`` writes, by its path.
    private static let patchedTexts = [
        "Sub/keep.txt": "keep\n", "changed.txt": "old\n", "from.txt": "from\n", "gone.txt": "gone\n",
    ]

    /// Makes a session folder with the files of ``patchedTexts``.
    ///
    /// - Returns: The session folder and its endpoint.
    private static func makePatchSetup() throws -> Setup {
        let setup = Setup()
        for (path, text) in patchedTexts {
            try setup.write(path, text: text)
        }
        return setup
    }

    @Test("patchFiles gives the action and the path of each added, changed, removed and moved file")
    func patchFilesGivesEachFile() async throws {
        let setup = try Self.makePatchSetup()

        let payload = try await setup.run(
            Self.patchFiles, variables: ["patch": .string(Self.patchOfEachType(in: setup.root))]
        ).object("patchFiles")

        let files = try #require(payload["files"] as? [[String: Any]])
        #expect(
            files.map { file in ["action", "path", "movedTo"].map { file[$0] as? String } } == [
                ["added", "added.txt", nil],
                ["modified", "changed.txt", nil],
                ["deleted", "gone.txt", nil],
                ["moved", "from.txt", "Sub/to.txt"],
            ])
    }

    @Test("one patch gives one change with all its files")
    func onePatchGivesOneChange() async throws {
        let setup = try Self.makePatchSetup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await setup.run(
            Self.patchFiles, variables: ["patch": .string(Self.patchOfEachType(in: setup.root))])

        let changes = try await Self.changes(of: setup, after: cursor)
        #expect(
            changes.map { change in change.map(Set.init) } == [
                [["added.txt", "Sub/to.txt"], ["changed.txt"], ["gone.txt", "from.txt"]]
            ])
    }

    /// The last section of a patch that fails, with the code of its error.
    enum FailingSection: String, CaseIterable, Sendable {
        case findWithNoMatch, pathOutsideTheRoot, moveOutsideTheRoot, addOfAFile, deleteOfNothing, updateOfNothing
        case writeThatFails, deleteThatFails

        /// The text of the section.
        ///
        /// - Parameter root: The session folder.
        /// - Returns: The section.
        func text(in root: URL) -> String {
            let pair = "*** Find:\nkeep\n*** Replace:\nKEEP"
            return switch self {
            case .findWithNoMatch:
                "*** Update File: \(root.path)/Sub/keep.txt\n*** Find:\nnothing like this line\n*** Replace:\nx"
            case .pathOutsideTheRoot: "*** Add File: \(root.path)/../outside.txt\n+x"
            case .moveOutsideTheRoot:
                "*** Update File: \(root.path)/Sub/keep.txt\n*** Move to: /private/outside.txt"
            case .addOfAFile: "*** Add File: \(root.path)/Sub/keep.txt\n+x"
            case .deleteOfNothing: "*** Delete File: \(root.path)/absent.txt"
            case .updateOfNothing: "*** Update File: \(root.path)/absent.txt\n\(pair)"
            case .writeThatFails: "*** Update File: \(root.path)/Sub/keep.txt\n\(pair)"
            case .deleteThatFails: "*** Delete File: \(root.path)/Sub/keep.txt"
            }
        }

        /// The code of the error that the patch gives.
        var code: String {
            switch self {
            case .pathOutsideTheRoot, .moveOutsideTheRoot: "PATH_REFUSED"
            case .findWithNoMatch, .addOfAFile, .deleteOfNothing, .updateOfNothing, .writeThatFails, .deleteThatFails:
                "INVALID_FILE"
            }
        }

        /// Whether the disk refuses a change of `Sub/keep.txt`.
        var locksTheFile: Bool {
            self == .writeThatFails || self == .deleteThatFails
        }
    }

    @Test("a patch whose last section fails changes no file", arguments: FailingSection.allCases)
    func aPatchThatFailsChangesNoFile(section: FailingSection) async throws {
        let setup = try Self.makePatchSetup()
        let locked = setup.root.appendingPathComponent("Sub/keep.txt").path
        #expect(TestSupport.setImmutable(locked, to: section.locksTheFile))
        defer { TestSupport.setImmutable(locked, to: false) }
        let sections = Self.patchOfEachType(in: setup.root)
            .replacingOccurrences(of: "*** End Patch", with: section.text(in: setup.root) + "\n*** End Patch")

        let reply = try await setup.run(Self.patchFiles, variables: ["patch": .string(sections)])

        #expect(reply.codes == [section.code], "messages: \(reply.messages)")
        #expect(!reply.messages.contains { $0.contains(setup.root.path) }, "messages: \(reply.messages)")
        let paths = try FileManager.default.subpathsOfDirectory(atPath: setup.root.path)
        let texts = paths.compactMap { path in setup.text(of: path).map { (path, $0) } }
        #expect(Dictionary(uniqueKeysWithValues: texts) == Self.patchedTexts)
    }

    @Test("patchFiles with an envelope that does not parse gives INVALID_FILE")
    func patchFilesWithABadEnvelopeIsInvalid() async throws {
        let reply = try await Setup().run(Self.patchFiles, variables: ["patch": .string("not a patch")])

        #expect(reply.codes == ["INVALID_FILE"])
    }

    // MARK: - addFolder and removeFolder

    @Test("addFolder makes the folder and its absent parents, as the makeDirectory verb does")
    func addFolderMakesTheFolder() async throws {
        let setup = Setup()

        let payload = try await setup.run(
            #"mutation { addFolder(input: { path: "One/Two" }) { path created } }"#
        ).object("addFolder")

        #expect(payload["path"] as? String == "One/Two" && payload["created"] as? Bool == true)
    }

    @Test("addFolder of a folder that is there gives created false, as the makeDirectory verb does")
    func addFolderOfAFolderThatIsThereMakesNothing() async throws {
        let setup = Setup()
        try setup.makeFolder("One")

        let payload = try await setup.run(
            #"mutation { addFolder(input: { path: "One" }) { created } }"#
        ).object("addFolder")

        #expect(payload["created"] as? Bool == false)
    }

    @Test("addFolder takes makeDirectory, the name of its verb, as an alias")
    func addFolderTakesItsAlias() async throws {
        let reply = try await Setup().run(#"mutation { makeDirectory(input: { path: "One" }) { path } }"#)

        #expect(reply.rewrote("makeDirectory", to: "addFolder"), "rewrites: \(reply.rewrites)")
    }

    @Test("removeFolder takes removeDirectory, the name of its verb, as an alias")
    func removeFolderTakesItsAlias() async throws {
        let setup = Setup()
        try setup.makeFolder("Empty")

        let reply = try await setup.run(#"mutation { removeDirectory(input: { path: "Empty" }) { id } }"#)

        #expect(reply.rewrote("removeDirectory", to: "removeFolder"), "rewrites: \(reply.rewrites)")
    }

    @Test("removeFolder gives the id and the path of the folder")
    func removeFolderGivesTheIdAndThePath() async throws {
        let setup = Setup()
        try setup.makeFolder("Empty")

        let payload = try await setup.run(
            #"mutation { removeFolder(input: { path: "Empty" }) { id path } }"#
        ).object("removeFolder")

        #expect(payload as? [String: String] == ["id": "Empty", "path": "Empty"])
    }

    @Test("removeFolder of a path where there is nothing gives NOT_FOUND")
    func removeFolderOfAnAbsentFolderIsNotFound() async throws {
        let reply = try await Setup().run(#"mutation { removeFolder(input: { path: "Absent" }) { id } }"#)

        #expect(reply.codes == ["NOT_FOUND"])
    }

    @Test("removeFolder of a symlink gives the link, as the removeDirectory verb removes the link only")
    func removeFolderOfASymlinkGivesTheLink() async throws {
        let setup = Setup(allowSymlinks: true)
        try setup.write("Target/a.txt", text: Self.text)
        try FileManager.default.createSymbolicLink(
            at: setup.root.appendingPathComponent("Link"),
            withDestinationURL: setup.root.appendingPathComponent("Target"))

        let payload = try await setup.run(
            #"mutation { removeFolder(input: { path: "Link" }) { id } }"#
        ).object("removeFolder")

        #expect(payload["id"] as? String == "Link" && setup.text(of: "Target/a.txt") == Self.text)
    }

    @Test("removeFolder with recursive true removes the folder and the files in it")
    func removeFolderRemovesTheTree() async throws {
        let setup = Setup()
        try setup.write("Tree/a.txt")
        try setup.write("Tree/Sub/b.txt")

        let payload = try await setup.run(
            #"mutation { removeFolder(input: { path: "Tree", recursive: true }) { path removed filesRemoved } }"#
        ).object("removeFolder")

        #expect(
            [payload["path"] as? String, (payload["removed"] as? Bool).map(String.init),
             (payload["filesRemoved"] as? Int).map(String.init)]
                == ["Tree", "true", "2"])
    }

    @Test("removeFolder of a folder that is not empty, with no recursive, gives INVALID_FILE")
    func removeFolderOfAFullFolderIsInvalid() async throws {
        let setup = Setup()
        try setup.write("Tree/a.txt")

        let reply = try await setup.run(#"mutation { removeFolder(input: { path: "Tree" }) { removed } }"#)

        #expect(reply.codes == ["INVALID_FILE"])
    }

    // MARK: - The paths of a message

    /// A call that fails, because `Locked` is a folder that refuses each
    /// change, or because the call is not correct. Each call gives an absolute
    /// path in the session folder.
    enum RefusedCall: String, CaseIterable, Sendable {
        case addFile, addFileInAnAbsentFolder, updateFileWithContent, updateFileWithEdits, updateOfAReadOnlyFile
        case updateOfABinaryFile, removeFile, removeFileOfAFolder, patchFiles, addFolder, addFolderOnAFile
        case removeFolder, removeFolderOfAFile, removeFolderOfTheRoot, pathThroughTheParent, glob, grep
        case updateOfAReadOnlyFileWithContent, updateOfAFolderWithContent, updateWithContentAndEdits
        case updateWithNoChange, updateOfAnAbsentFile, removeOfAnAbsentFile, removeOfAnAbsentFolder
        case files, filesInAnAbsentFolder, filesOfAFile, filesThroughTheParent

        /// The document of the call.
        ///
        /// - Parameter root: The session folder.
        /// - Returns: The document.
        func document(in root: URL) -> String {
            let folder = "\(root.path)/Locked"
            let edit = #"find: ["hello"], replace: ["goodbye"]"#
            return switch self {
            case .addFile: #"mutation { addFile(input: { path: "\#(folder)/b.txt", content: "x" }) { id } }"#
            case .addFileInAnAbsentFolder:
                #"mutation { addFile(input: { path: "\#(folder)/No/b.txt", content: "x" }) { id } }"#
            case .updateFileWithContent, .updateOfAReadOnlyFileWithContent:
                #"mutation { updateFile(input: { path: "\#(folder)/a.txt", content: "x" }) { id } }"#
            case .updateFileWithEdits, .updateOfAReadOnlyFile, .updateOfABinaryFile:
                #"mutation { updateFile(input: { path: "\#(folder)/a.txt", \#(edit) }) { id } }"#
            case .removeFile: #"mutation { removeFile(input: { path: "\#(folder)/a.txt" }) { id } }"#
            case .removeFileOfAFolder: #"mutation { removeFile(input: { path: "\#(folder)" }) { id } }"#
            case .patchFiles: FilesGraphMutationTests.patchFiles
            case .addFolder: #"mutation { addFolder(input: { path: "\#(folder)/New" }) { path } }"#
            case .addFolderOnAFile: #"mutation { addFolder(input: { path: "\#(folder)/a.txt" }) { path } }"#
            case .removeFolder: #"mutation { removeFolder(input: { path: "\#(folder)", recursive: true }) { id } }"#
            case .removeFolderOfAFile: #"mutation { removeFolder(input: { path: "\#(folder)/a.txt" }) { id } }"#
            case .removeFolderOfTheRoot: #"mutation { removeFolder(input: { path: "\#(root.path)" }) { id } }"#
            case .pathThroughTheParent: #"mutation { removeFile(input: { path: "\#(folder)/../a.txt" }) { id } }"#
            case .glob: #"{ glob(pattern: "*", path: "\#(folder)/No") { __typename } }"#
            case .grep: #"{ grep(pattern: "x", path: "\#(folder)/No.txt") { __typename } }"#
            case .updateOfAFolderWithContent:
                #"mutation { updateFile(input: { path: "\#(folder)", content: "x" }) { id } }"#
            case .updateWithContentAndEdits:
                #"mutation { updateFile(input: { path: "\#(folder)/a.txt", content: "x", \#(edit) }) { id } }"#
            case .updateWithNoChange: #"mutation { updateFile(input: { path: "\#(folder)/a.txt" }) { id } }"#
            case .updateOfAnAbsentFile:
                #"mutation { updateFile(input: { path: "\#(folder)/No.txt", content: "x" }) { id } }"#
            case .removeOfAnAbsentFile: #"mutation { removeFile(input: { path: "\#(folder)/No.txt" }) { id } }"#
            case .removeOfAnAbsentFolder: #"mutation { removeFolder(input: { path: "\#(folder)/No" }) { id } }"#
            case .files: #"{ files(path: "\#(folder)/No") { id } }"#
            case .filesInAnAbsentFolder: #"{ files(path: "\#(folder)/No/Inner") { id } }"#
            case .filesOfAFile: #"{ files(path: "\#(folder)/a.txt") { id } }"#
            case .filesThroughTheParent: #"{ files(path: "\#(folder)/../Locked") { id } }"#
            }
        }

        /// The code of the error.
        var code: String {
            switch self {
            case .pathThroughTheParent, .filesThroughTheParent: "PATH_REFUSED"
            case .updateOfAnAbsentFile, .removeOfAnAbsentFile, .removeOfAnAbsentFolder: "NOT_FOUND"
            case .addFile, .addFileInAnAbsentFolder, .updateFileWithContent, .updateFileWithEdits,
                .updateOfAReadOnlyFile, .updateOfABinaryFile, .removeFile, .removeFileOfAFolder, .patchFiles,
                .addFolder, .addFolderOnAFile, .removeFolder, .removeFolderOfAFile, .removeFolderOfTheRoot, .glob,
                .grep, .updateOfAReadOnlyFileWithContent, .updateOfAFolderWithContent, .updateWithContentAndEdits,
                .updateWithNoChange, .files, .filesInAnAbsentFolder, .filesOfAFile:
                "INVALID_FILE"
            }
        }

        /// The bytes of `Locked/a.txt`.
        var data: Data {
            self == .updateOfABinaryFile ? Data([0xFF]) : Data(FilesGraphMutationTests.text.utf8)
        }

        /// The permission bits of `Locked/a.txt`.
        var fileMode: Int {
            [.updateOfAReadOnlyFile, .updateOfAReadOnlyFileWithContent].contains(self) ? 0o444 : 0o644
        }

        /// The permission bits of a folder that refuses each change.
        static let lockedFolderMode = 0o555

        /// The permission bits of a folder that permits each change.
        static let openFolderMode = 0o755
    }

    @Test(
        "the message of a call that fails does not have the path of the session folder",
        arguments: RefusedCall.allCases)
    func aMessageDoesNotHaveThePathOfTheSessionFolder(call: RefusedCall) async throws {
        let setup = Setup()
        try setup.write("Locked/a.txt", data: call.data)
        let folder = setup.root.appendingPathComponent("Locked").path
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: call.fileMode], ofItemAtPath: folder + "/a.txt")
        try files.setAttributes([.posixPermissions: RefusedCall.lockedFolderMode], ofItemAtPath: folder)
        defer { try? files.setAttributes([.posixPermissions: RefusedCall.openFolderMode], ofItemAtPath: folder) }
        let variables: [String: Map] =
            call == .patchFiles ? ["patch": .string(Self.addPatch("Locked/p.txt", in: setup.root))] : [:]

        let reply = try await setup.run(call.document(in: setup.root), variables: variables)

        #expect(reply.codes == [call.code], "messages: \(reply.messages)")
        #expect(!reply.messages.contains { $0.contains(setup.root.path) }, "messages: \(reply.messages)")
    }

    @Test("the correction of updateFile has the relative paths of the file, the cause and the file that stays")
    func theCorrectionOfUpdateFileHasRelativePaths() async throws {
        let setup = Setup()
        try setup.write("Sub/a.txt", text: Self.text)
        let folder = setup.root.appendingPathComponent("Sub", isDirectory: true)
        #expect(TestSupport.setAppendOnly(folder, to: true))
        defer { TestSupport.setAppendOnly(folder, to: false) }

        let reply = try await setup.run(
            #"mutation { updateFile(input: { path: "Sub/a.txt", find: ["hello"], replace: ["goodbye"] }) { id } }"#)

        let temporaryFile = try #require(TestSupport.temporaryFileLeftovers(in: folder).first)
        #expect(
            reply.messages == [
                "The edit resolved but could not be committed: Sub/a.txt "
                    + "(could not replace Sub/a.txt: Operation not permitted) "
                    + "A new file that can be incomplete stays at Sub/\(temporaryFile)."
            ])
    }

    // MARK: - Who can write

    /// One call of each mutation of the endpoint, over the files that
    /// ``MutationCall/makeSetup(readOnly:recordsChanges:)`` writes.
    enum MutationCall: String, CaseIterable, Sendable {
        case addFile, updateFile, removeFile, patchFiles, addFolder, removeFolder

        /// Makes a session folder with `a.txt` and `Old/b.txt`, the files
        /// that the calls change.
        ///
        /// - Parameters:
        ///   - readOnly: Whether the session forbids the writes.
        ///   - recordsChanges: Whether the writes record their changes in the
        ///     change journal.
        /// - Returns: The session folder and its endpoint.
        static func makeSetup(readOnly: Bool = false, recordsChanges: Bool = false) throws -> Setup {
            let setup = Setup(readOnly: readOnly, recordsChanges: recordsChanges)
            try setup.write("a.txt", text: FilesGraphMutationTests.text)
            try setup.write("Old/b.txt", text: FilesGraphMutationTests.text)
            return setup
        }

        /// The document of the call.
        var document: String {
            switch self {
            case .addFile:
                #"mutation { addFile(input: { path: "new.txt", content: "x" }) { id } }"#
            case .updateFile:
                #"mutation { updateFile(input: { path: "a.txt", find: ["hello"], replace: ["goodbye"] }) { id } }"#
            case .removeFile:
                #"mutation { removeFile(input: { path: "a.txt" }) { id } }"#
            case .patchFiles:
                FilesGraphMutationTests.patchFiles
            case .addFolder:
                #"mutation { addFolder(input: { path: "New" }) { path } }"#
            case .removeFolder:
                #"mutation { removeFolder(input: { path: "Old", recursive: true }) { path } }"#
            }
        }

        /// The path of each file that the call records in the change journal,
        /// relative to the session folder. A journal change is a change of a
        /// file, so a new folder records none.
        var journalPaths: [String] {
            switch self {
            case .addFile: ["new.txt"]
            case .updateFile, .removeFile: ["a.txt"]
            case .patchFiles: ["p.txt"]
            case .addFolder: []
            case .removeFolder: ["Old/b.txt"]
            }
        }

        /// Runs the call.
        ///
        /// - Parameters:
        ///   - setup: The session folder and its endpoint.
        ///   - viewer: The client of the call, or `nil` for the agent.
        /// - Returns: The response.
        func run(on setup: Setup, viewer: GraphQLViewer? = nil) async throws -> GraphQLReply {
            let variables: [String: Map] =
                self == .patchFiles
                ? ["patch": .string(FilesGraphMutationTests.addPatch("p.txt", in: setup.root))] : [:]
            return try await setup.run(document, variables: variables, viewer: viewer)
        }
    }

    /// A device of the user, which can write.
    private static let deviceViewer = GraphQLViewer(clientId: "client-device", trust: .userDevice)

    /// Reads the changes that the endpoint recorded after a cursor. The read
    /// makes one more file, and the change of that file ends the list, so the
    /// read does not wait for a change that does not come.
    ///
    /// - Parameters:
    ///   - setup: The session folder and its endpoint.
    ///   - cursor: The cursor.
    /// - Returns: The `added`, `changed` and `removed` paths of each change.
    private static func changes(of setup: Setup, after cursor: String) async throws -> [[[String]]] {
        let lastFile = "the-last-change.txt"
        try setup.write(lastFile)
        await setup.graph.changes.rescan()
        var iterator = try await FilesGraphChangesTests.subscribe(to: setup.graph, after: cursor).makeAsyncIterator()
        var changes: [[[String]]] = []
        while true {
            let change = try await FilesGraphChangesTests.nextChange(of: &iterator)
            let paths = try #require([change["added"], change["changed"], change["removed"]] as? [[String]])
            guard !paths.joined().contains(lastFile) else {
                return changes
            }
            changes.append(paths)
        }
    }

    @Test("the calls of the guard tests are all the mutations of the schema")
    func theCallsAreAllTheMutations() throws {
        let mutation = try #require(try buildSchema(source: Setup().graph.schema).mutationType)

        #expect(try Set(mutation.fields().keys) == Set(MutationCall.allCases.map(\.rawValue)))
    }

    @Test(
        "each mutation of an external client gives the shared EXTERNAL_CLIENT_READ_ONLY error",
        arguments: MutationCall.allCases)
    func anExternalClientGetsTheSharedError(call: MutationCall) async throws {
        let reply = try await call.run(on: MutationCall.makeSetup(), viewer: .external())

        let error = GraphQLToolkitError.externalClientReadOnly
        #expect(reply.codes == [error.code] && reply.messages == [error.message])
    }

    @Test("each mutation of an external client changes nothing", arguments: MutationCall.allCases)
    func anExternalClientChangesNothing(call: MutationCall) async throws {
        let setup = try MutationCall.makeSetup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await call.run(on: setup, viewer: .external())

        #expect(try await Self.changes(of: setup, after: cursor).isEmpty)
    }

    @Test("each mutation on a read-only session gives FILE_READ_ONLY", arguments: MutationCall.allCases)
    func aReadOnlySessionGivesFileReadOnly(call: MutationCall) async throws {
        let reply = try await call.run(on: MutationCall.makeSetup(readOnly: true), viewer: Self.deviceViewer)

        #expect(reply.codes == ["FILE_READ_ONLY"])
    }

    @Test("each mutation on a read-only session changes nothing", arguments: MutationCall.allCases)
    func aReadOnlySessionChangesNothing(call: MutationCall) async throws {
        let setup = try MutationCall.makeSetup(readOnly: true)
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await call.run(on: setup)

        #expect(try await Self.changes(of: setup, after: cursor).isEmpty)
    }

    @Test("a mutation with a path outside the session folder gives PATH_REFUSED")
    func aPathOutsideTheRootIsRefused() async throws {
        let reply = try await Setup().run(#"mutation { addFile(input: { path: "../a.md", content: "x" }) { id } }"#)

        #expect(reply.codes == ["PATH_REFUSED"])
    }

    // MARK: - The change journal and the change feed

    @Test("each mutation records the files that it changed in the change journal", arguments: MutationCall.allCases)
    func aWriteGoesToTheJournal(call: MutationCall) async throws {
        let setup = try MutationCall.makeSetup(recordsChanges: true)

        _ = try await call.run(on: setup)
        let changes = await setup.context.changes.drain().changes

        #expect(changes.map(\.path) == call.journalPaths.map { setup.root.appendingPathComponent($0).path })
    }

    @Test("each mutation of a device of the user gives one change in changes(after:)", arguments: MutationCall.allCases)
    func aWriteGivesOneChange(call: MutationCall) async throws {
        let setup = try MutationCall.makeSetup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await call.run(on: setup, viewer: Self.deviceViewer)

        #expect(try await Self.changes(of: setup, after: cursor).count == 1)
    }

    @Test(
        "the remove of an empty folder gives one change",
        arguments: [
            #"mutation { removeFolder(input: { path: "Empty" }) { path } }"#,
            #"mutation { removeFile(input: { path: "Empty", directory: true }) { id } }"#,
        ])
    func theRemoveOfAnEmptyFolderGivesOneChange(document: String) async throws {
        let setup = Setup()
        try setup.makeFolder("Empty")
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await setup.run(document)

        #expect(try await Self.changes(of: setup, after: cursor) == [[[], [], ["Empty"]]])
    }

    /// Makes a session folder with the empty folder `Logs`, in a repository
    /// that ignores `*.log` and `build/`. The host excludes `*.tmp` and
    /// `cache/`.
    ///
    /// - Returns: The session folder and its endpoint.
    private static func makeSetupWithRules() throws -> Setup {
        let setup = Setup(excludePatterns: ["*.tmp", "cache/"])
        try setup.write(".gitignore", text: "*.log\nbuild/\n")
        try setup.makeFolder("Logs")
        try GitFixture.initRepository(at: setup.root)
        return setup
    }

    @Test(
        "a write of an item that a rule excludes into an empty folder gives no change, and its remove gives none",
        arguments: zip(
            [
                #"mutation { addFile(input: { path: "Logs/a.log", content: "x" }) { id } }"#,
                #"mutation { addFile(input: { path: "Logs/a.tmp", content: "x" }) { id } }"#,
                #"mutation { addFolder(input: { path: "Logs/build" }) { path } }"#,
                #"mutation { addFolder(input: { path: "Logs/cache" }) { path } }"#,
            ],
            ["Logs/a.log", "Logs/a.tmp", "Logs/build", "Logs/cache"]))
    func anExcludedWriteGivesNoChange(write: String, path: String) async throws {
        let setup = try Self.makeSetupWithRules()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        let codes = try await setup.run(write).codes
        try FileManager.default.removeItem(at: setup.root.appendingPathComponent(path))
        await setup.graph.changes.rescan()

        #expect(codes.isEmpty)
        #expect(try await Self.changes(of: setup, after: cursor).isEmpty)
    }

    @Test("a symbolic link that comes into an empty folder gives no change")
    func aSymbolicLinkGivesNoChange() async throws {
        let setup = try Self.makeSetupWithRules()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        try FileManager.default.createSymbolicLink(
            at: setup.root.appendingPathComponent("Logs/link"),
            withDestinationURL: setup.root.appendingPathComponent(".gitignore"))
        await setup.graph.changes.rescan()

        #expect(try await Self.changes(of: setup, after: cursor).isEmpty)
    }

    @Test("addFolder with parents gives the new parent when git ignores the last folder of the path")
    func addFolderGivesTheParentOfAnIgnoredFolder() async throws {
        let setup = try Self.makeSetupWithRules()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await setup.run(
            #"mutation { addFolder(input: { path: "Sources/build", parents: true }) { path } }"#)

        #expect(try await Self.changes(of: setup, after: cursor) == [[["Sources"], [], []]])
    }

    @Test("a write of a mutation is in the change feed when the response comes")
    func aWriteIsInTheChangeFeed() async throws {
        let setup = Setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        _ = try await setup.run(Self.addFile)

        #expect(try await GraphQLReply.cursor(of: setup.graph) != cursor)
    }

    @Test("mutations that run at the same time each give their own change")
    func concurrentWritesEachGiveOneChange() async throws {
        let setup = Setup()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)
        let files = (1...Self.concurrentWriteCount).map { "file\($0).txt" }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for file in files {
                group.addTask {
                    _ = try await setup.run(#"mutation { addFile(input: { path: "\#(file)", content: "x" }) { id } }"#)
                }
            }
            try await group.waitForAll()
        }

        let changes = try await Self.changes(of: setup, after: cursor)
        #expect(Set(changes) == Set(files.map { [[$0], [], []] }) && changes.count == files.count)
    }
}
