// `FilesDeniedPathsTests` — the denied paths of a host, seen through the
// verbs of the files capability.
//
// The source request (ACPAgent hotfix 3): a Keychain secret resolves only at
// the address that a person set, and the agent keeps that record in
// `secrets/addresses.json` in its local home. The model's files capability
// must not read or write it. Each verb refuses a denied file and each path in
// a denied folder; the guard resolves symbolic links and `..` first, and it
// compares by the rule of a volume with no letter case. glob and grep skip a
// denied path and name it with the reason `denied`. A path next to a denied
// path stays open.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the denied paths of the files capability.
@Suite(.ownsTemporaryDirectories) struct FilesDeniedPathsTests {

    /// The denied targets of each verb: the denied file, and a file in the
    /// denied folder.
    static let deniedTargets = [DeniedPathsFixture.deniedFile, DeniedPathsFixture.fileInDeniedFolder]

    /// The content that each write gives.
    private static let newText = "changed\n"

    /// The grep output mode that answers the matching files only.
    private static let filesWithMatchesMode = "filesWithMatches"

    /// Makes the fixture and its context.
    ///
    /// - Parameter allowSymlinks: Whether the path guard follows a symlink.
    /// - Returns: The fixture and the context.
    private static func session(allowSymlinks: Bool = false) throws -> (DeniedPathsFixture, FileContext) {
        let fixture = try DeniedPathsFixture(named: "FilesDeniedPathsTests")
        return (fixture, fixture.context(allowSymlinks: allowSymlinks))
    }

    /// Applies a patch envelope.
    ///
    /// - Parameters:
    ///   - body: The sections of the patch, between the envelope markers.
    ///   - context: The session context.
    /// - Returns: The result of the verb.
    private static func patch(_ body: String, in context: FileContext) async throws -> PatchResult {
        try await Patch(context: context).call(arguments: PatchArguments(patch: "*** Begin Patch\n\(body)\n*** End Patch\n"))
    }

    // MARK: Each verb

    @Test("read refuses a denied path", arguments: deniedTargets)
    func readRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await Read(context: context).call(arguments: ReadArguments(path: path))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("write refuses a denied path", arguments: deniedTargets)
    func writeRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await Write(context: context).call(arguments: WriteArguments(path: path, content: Self.newText))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("write leaves the denied file as it was")
    func writeLeavesTheDeniedFile() async throws {
        let (fixture, context) = try Self.session()
        _ = try await Write(context: context)
            .call(arguments: WriteArguments(path: DeniedPathsFixture.deniedFile, content: Self.newText))
        let text = try String(contentsOfFile: fixture.absolutePath(DeniedPathsFixture.deniedFile), encoding: .utf8)
        #expect(text == DeniedPathsFixture.text)
    }

    @Test("edit refuses a denied path", arguments: deniedTargets)
    func editRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await Edit(context: context)
            .call(arguments: EditArguments(path: path, find: [DeniedPathsFixture.needle], replace: ["x"]))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("patch refuses an update of a denied path", arguments: deniedTargets)
    func patchUpdateRefuses(_ path: String) async throws {
        let (fixture, context) = try Self.session()
        let result = try await Self.patch(
            "*** Update File: \(fixture.absolutePath(path))\n*** Find:\n\(DeniedPathsFixture.needle)\n*** Replace:\nx",
            in: context)
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("patch refuses a new file in the denied folder")
    func patchAddRefuses() async throws {
        let (fixture, context) = try Self.session()
        let result = try await Self.patch(
            "*** Add File: \(fixture.absolutePath(DeniedPathsFixture.deniedFolder + "/new.txt"))\n+x", in: context)
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("patch refuses a move from a denied path", arguments: deniedTargets)
    func patchMoveFromRefuses(_ path: String) async throws {
        let (fixture, context) = try Self.session()
        let result = try await Self.patch(
            "*** Update File: \(fixture.absolutePath(path))\n*** Move to: \(fixture.absolutePath("moved.txt"))",
            in: context)
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("patch refuses a move to a denied path", arguments: deniedTargets)
    func patchMoveToRefuses(_ path: String) async throws {
        let (fixture, context) = try Self.session()
        try FileManager.default.removeItem(atPath: fixture.absolutePath(path))
        let result = try await Self.patch(
            "*** Update File: \(fixture.absolutePath(DeniedPathsFixture.openFile))\n*** Move to: \(fixture.absolutePath(path))",
            in: context)
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("delete refuses a denied path", arguments: deniedTargets)
    func deleteRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await Delete(context: context).call(arguments: DeleteArguments(path: path))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("trash file refuses a denied path", arguments: deniedTargets)
    func trashRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await TrashFile(path: path).execute(in: context)
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("trash file refuses a folder that holds a denied path")
    func trashRefusesAFolderThatHoldsADeniedPath() async throws {
        let (_, context) = try Self.session()
        let result = try await TrashFile(path: DeniedPathsFixture.secretsFolder, recursive: true).execute(in: context)
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("makeDirectory refuses a folder in the denied folder")
    func makeDirectoryRefuses() async throws {
        let (_, context) = try Self.session()
        let result = try await MakeDirectory(context: context)
            .call(arguments: MakeDirectoryArguments(path: DeniedPathsFixture.deniedFolder + "/new"))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test(
        "removeDirectory refuses the denied folder, a folder in it, and a folder that holds a denied path",
        arguments: [
            DeniedPathsFixture.deniedFolder, DeniedPathsFixture.folderInDeniedFolder, DeniedPathsFixture.secretsFolder,
        ])
    func removeDirectoryRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await RemoveDirectory(context: context)
            .call(arguments: RemoveDirectoryArguments(path: path, recursive: true))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test(
        "list refuses the denied folder and a folder in it",
        arguments: [DeniedPathsFixture.deniedFolder, DeniedPathsFixture.folderInDeniedFolder])
    func listRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await List(context: context).call(arguments: ListArguments(path: path))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("grep of one denied file refuses it", arguments: deniedTargets)
    func grepOfOneFileRefuses(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await Grep(context: context)
            .call(arguments: GrepArguments(pattern: DeniedPathsFixture.needle, path: path))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("glob of the denied folder refuses it")
    func globOfTheDeniedFolderRefuses() async throws {
        let (_, context) = try Self.session()
        let result = try await Glob(context: context)
            .call(arguments: GlobArguments(pattern: "*.txt", path: DeniedPathsFixture.deniedFolder))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("read refuses the absolute path of the denied file")
    func readRefusesTheAbsolutePath() async throws {
        let (fixture, context) = try Self.session()
        let result = try await Read(context: context)
            .call(arguments: ReadArguments(path: fixture.absolutePath(DeniedPathsFixture.deniedFile)))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    // MARK: Other paths to the same file

    @Test("read refuses a symlink to the denied file, whether the guard follows a symlink or not", arguments: [true, false])
    func readRefusesALinkToTheDeniedFile(_ allowSymlinks: Bool) async throws {
        let (fixture, context) = try Self.session(allowSymlinks: allowSymlinks)
        try fixture.link("link.json", to: DeniedPathsFixture.deniedFile)
        let result = try await Read(context: context).call(arguments: ReadArguments(path: "link.json"))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("read refuses a file through a symlink to the denied folder", arguments: [true, false])
    func readRefusesThroughALinkToTheDeniedFolder(_ allowSymlinks: Bool) async throws {
        let (fixture, context) = try Self.session(allowSymlinks: allowSymlinks)
        try fixture.link("door", to: DeniedPathsFixture.deniedFolder)
        let result = try await Read(context: context).call(arguments: ReadArguments(path: "door/key.txt"))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("write refuses a new file through a symlink to the denied folder")
    func writeRefusesThroughALinkToTheDeniedFolder() async throws {
        let (fixture, context) = try Self.session()
        try fixture.link("door", to: DeniedPathsFixture.deniedFolder)
        let result = try await Write(context: context)
            .call(arguments: WriteArguments(path: "door/new.txt", content: Self.newText))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("list refuses a path whose .. goes back into the denied folder")
    func listRefusesAParentStepIntoTheDeniedFolder() async throws {
        let (_, context) = try Self.session()
        let result = try await List(context: context)
            .call(arguments: ListArguments(path: DeniedPathsFixture.folderInDeniedFolder + "/.."))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test(
        "read refuses another letter case of a denied path",
        arguments: ["SECRETS/Addresses.JSON", "Vault/KEY.txt"])
    func readRefusesAnotherLetterCase(_ path: String) async throws {
        let (_, context) = try Self.session()
        let result = try await Read(context: context).call(arguments: ReadArguments(path: path))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("write refuses a new file under another letter case of the denied folder")
    func writeRefusesAnotherLetterCaseOfTheDeniedFolder() async throws {
        let (_, context) = try Self.session()
        let result = try await Write(context: context)
            .call(arguments: WriteArguments(path: "VAULT/new.txt", content: Self.newText))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("write refuses a denied file that does not exist yet")
    func writeRefusesADeniedFileThatIsNotThere() async throws {
        let (fixture, context) = try Self.session()
        try FileManager.default.removeItem(atPath: fixture.absolutePath(DeniedPathsFixture.secretsFolder))
        try FileManager.default.createDirectory(
            atPath: fixture.absolutePath(DeniedPathsFixture.secretsFolder), withIntermediateDirectories: false)
        let result = try await Write(context: context)
            .call(arguments: WriteArguments(path: DeniedPathsFixture.deniedFile, content: Self.newText))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("list gives the root for a path whose .. goes out of the denied folder")
    func listGivesTheRootForAParentStepOutOfTheDeniedFolder() async throws {
        let (_, context) = try Self.session()
        let result = try await List(context: context)
            .call(arguments: ListArguments(path: DeniedPathsFixture.deniedFolder + "/.."))
        #expect(result.correction == nil, "the correction was: \(result.correction ?? "")")
    }

    @Test("read refuses another Unicode form and letter case of a denied folder")
    func readRefusesAnotherUnicodeForm() async throws {
        let (fixture, _) = try Self.session()
        let folder = "Caf\u{E9}"
        try FileManager.default.createDirectory(atPath: fixture.absolutePath(folder), withIntermediateDirectories: false)
        try Data(DeniedPathsFixture.text.utf8).write(to: URL(fileURLWithPath: fixture.absolutePath(folder + "/menu.txt")))
        let context = FileContext(
            root: fixture.root, deniedPaths: FilesDeniedPaths([fixture.root.appendingPathComponent(folder)]))
        let result = try await Read(context: context).call(arguments: ReadArguments(path: "CAFE\u{301}/menu.txt"))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("a denied URL with no scheme names a path relative to the session root")
    func aRelativeDeniedURLIsRelativeToTheRoot() async throws {
        let (fixture, _) = try Self.session()
        let url = try #require(URL(string: DeniedPathsFixture.deniedFile))
        let context = FileContext(root: fixture.root, deniedPaths: FilesDeniedPaths([url]))
        let result = try await Read(context: context).call(arguments: ReadArguments(path: DeniedPathsFixture.deniedFile))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("a relative file URL names a path relative to the session root, not to the process folder")
    func aRelativeFileURLIsRelativeToTheRoot() async throws {
        let (fixture, _) = try Self.session()
        let url = URL(fileURLWithPath: DeniedPathsFixture.deniedFile)
        let context = FileContext(root: fixture.root, deniedPaths: FilesDeniedPaths([url]))
        let result = try await Read(context: context).call(arguments: ReadArguments(path: DeniedPathsFixture.deniedFile))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("a relative URL with an explicit base names the path in that base")
    func aRelativeURLWithABaseIsInItsBase() async throws {
        let (fixture, _) = try Self.session()
        let base = fixture.root.appendingPathComponent(DeniedPathsFixture.secretsFolder, isDirectory: true)
        let url = URL(fileURLWithPath: "addresses.json", relativeTo: base)
        let context = FileContext(root: fixture.root, deniedPaths: FilesDeniedPaths([url]))
        let result = try await Read(context: context).call(arguments: ReadArguments(path: DeniedPathsFixture.deniedFile))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("a relative URL with a relative base names a path relative to the session root")
    func aRelativeURLWithARelativeBaseIsInTheRoot() async throws {
        let (fixture, _) = try Self.session()
        let base = try #require(URL(string: DeniedPathsFixture.secretsFolder + "/"))
        let url = try #require(URL(string: "addresses.json", relativeTo: base))
        let context = FileContext(root: fixture.root, deniedPaths: FilesDeniedPaths([url]))
        let result = try await Read(context: context).call(arguments: ReadArguments(path: DeniedPathsFixture.deniedFile))
        #expect(DeniedPathsFixture.isDenied(result.correction), "the correction was: \(result.correction ?? "")")
    }

    @Test("the guard decides the absolute denied paths one time, when it is made")
    func theGuardKeepsTheAbsolutePathsOfItsStart() throws {
        let (fixture, _) = try Self.session()
        let context = FileContext(
            root: fixture.root, deniedPaths: FilesDeniedPaths([URL(fileURLWithPath: DeniedPathsFixture.deniedFile)]))
        #expect(context.pathGuard.deniedAbsolutePaths == [fixture.absolutePath(DeniedPathsFixture.deniedFile)])
    }

    // MARK: The paths next to a denied path

    @Test("read gives the file next to the denied file")
    func readGivesTheNeighbor() async throws {
        let (_, context) = try Self.session()
        let result = try await Read(context: context).call(arguments: ReadArguments(path: DeniedPathsFixture.neighborFile))
        #expect(result.correction == nil, "the correction was: \(result.correction ?? "")")
    }

    @Test("write changes the file next to the denied file")
    func writeChangesTheNeighbor() async throws {
        let (_, context) = try Self.session()
        let result = try await Write(context: context)
            .call(arguments: WriteArguments(path: DeniedPathsFixture.neighborFile, content: Self.newText))
        #expect(result.correction == nil, "the correction was: \(result.correction ?? "")")
    }

    @Test("list gives the folder that holds the denied file")
    func listGivesTheSecretsFolder() async throws {
        let (_, context) = try Self.session()
        let result = try await List(context: context).call(arguments: ListArguments(path: DeniedPathsFixture.secretsFolder))
        #expect(result.correction == nil, "the correction was: \(result.correction ?? "")")
    }

    // MARK: The search walks

    @Test("glob skips the denied file and names it with the reason denied")
    func globSkipsTheDeniedFile() async throws {
        let (_, context) = try Self.session()
        let result = try await Glob(context: context).call(arguments: GlobArguments(pattern: "*.json"))
        #expect(
            result.skipped?.files.map { [$0.file, $0.reason] }
                == [[DeniedPathsFixture.deniedFile, DeniedPathsFixture.deniedReason]])
    }

    @Test("glob gives no denied file")
    func globGivesNoDeniedFile() async throws {
        let (_, context) = try Self.session()
        let result = try await Glob(context: context).call(arguments: GlobArguments(pattern: "*.txt"))
        #expect(result.files == [DeniedPathsFixture.openFile])
    }

    @Test("glob names the denied folder one time, and no file in it")
    func globNamesTheDeniedFolder() async throws {
        let (_, context) = try Self.session()
        let result = try await Glob(context: context).call(arguments: GlobArguments(pattern: "*.txt"))
        #expect(
            result.skipped?.files.map { [$0.file, $0.reason] }
                == [[DeniedPathsFixture.deniedFolder, DeniedPathsFixture.deniedReason]])
    }

    @Test("grep gives no denied file")
    func grepGivesNoDeniedFile() async throws {
        let (_, context) = try Self.session()
        let result = try await Grep(context: context)
            .call(arguments: GrepArguments(pattern: DeniedPathsFixture.needle, outputMode: Self.filesWithMatchesMode))
        #expect(result.files?.sorted() == [DeniedPathsFixture.openFile, DeniedPathsFixture.neighborFile].sorted())
    }

    @Test("grep names each denied path one time with the reason denied")
    func grepNamesTheDeniedPaths() async throws {
        let (_, context) = try Self.session()
        let result = try await Grep(context: context)
            .call(arguments: GrepArguments(pattern: DeniedPathsFixture.needle, outputMode: Self.filesWithMatchesMode))
        #expect(
            result.skipped?.files.map { [$0.file, $0.reason] }.sorted { $0[0] < $1[0] }
                == [
                    [DeniedPathsFixture.deniedFile, DeniedPathsFixture.deniedReason],
                    [DeniedPathsFixture.deniedFolder, DeniedPathsFixture.deniedReason],
                ])
    }

    @Test("list of the root shows no denied entry")
    func listOfTheRootShowsNoDeniedEntry() async throws {
        let (_, context) = try Self.session()
        let result = try await List(context: context).call(arguments: ListArguments())
        #expect(!result.entries.contains(DeniedPathsFixture.deniedFolder + "/"))
    }

    @Test("list of the folder that holds the denied file shows the neighbor and not the denied file")
    func listOfTheSecretsFolderShowsOnlyTheNeighbor() async throws {
        let (_, context) = try Self.session()
        let result = try await List(context: context).call(arguments: ListArguments(path: DeniedPathsFixture.secretsFolder))
        #expect(result.entries == ["addresses.json.bak"])
    }

    // MARK: Composition

    @Test("withFiles gives the denied paths to the verbs that a snippet calls")
    func builderGivesTheDeniedPathsToTheSnippetVerbs() async throws {
        let fixture = try DeniedPathsFixture(named: "FilesDeniedPathsTests")
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: fixture.root, deniedPaths: fixture.deniedPaths, folderWatch: .testProcessWatcher)
            .buildRegistry()
        let output = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: """
                    const read = await tools.files.read({ path: "\(DeniedPathsFixture.deniedFile)" });
                    return read.correction ?? "";
                    """))
        #expect(DeniedPathsFixture.isDenied(try RunOutput.decoded(String.self, from: output)))
    }
}
