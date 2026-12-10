// `GitDeniedPathsTests` — the denied paths of a host in the verbs of the git
// capability.
//
// The source request (card `^n6fen6w`, ACPAgent's hotfix 3): a repository at
// the home of the agent (a dotfiles repository) holds the record of the
// secrets, `secrets/addresses.json`. The git capability takes the same
// `FilesDeniedPaths` as the files capability, and it resolves them with the
// same path guard.
//
// The capability is read-only (git.md § "Decisions", item 2): no verb writes
// the work folder or the index. So the rules are these. A verb that names a
// denied path gives the refusal of the guard as its correction. A list gives
// no denied path. A patch gives no section of a denied path. And no verb
// changes a denied file, on the disk or in the index.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the denied paths of the git verbs (card `^n6fen6w`).
@Suite("GitDeniedPathsTests")
struct GitDeniedPathsTests {

    /// The ref of the commit before HEAD.
    private static let previousRef = "HEAD~1"

    /// The range of the last commit.
    private static let lastCommitRange = "HEAD~1..HEAD"

    // MARK: - A path argument

    /// `blame` of the denied file gives the refusal of the guard.
    @Test("blame of the denied file gives the refusal of the host")
    func blameOfTheDeniedFileIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: GitDeniedPathsFixture.deniedFile))

        #expect(DeniedPathsFixture.isDenied(result.correction) && result.lines.isEmpty)
    }

    /// `blame` of a file in the denied folder gives the refusal of the guard.
    @Test("blame of a file in the denied folder gives the refusal of the host")
    func blameOfAFileInTheDeniedFolderIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: GitDeniedPathsFixture.fileInDeniedFolder))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    /// `blame` at a ref reads the blob, and the guard refuses that path too.
    @Test("blame of the denied file at a ref gives the refusal of the host")
    func blameOfTheDeniedFileAtARefIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: GitDeniedPathsFixture.deniedFile, rev: Self.previousRef))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    /// The guard compares by the rule of a volume with no letter case.
    @Test("blame of another spelling of the denied file gives the refusal of the host")
    func blameOfAnotherSpellingIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: GitDeniedPathsFixture.deniedFile.uppercased()))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    /// A symbolic link to the denied file gives the refusal of the host, not
    /// the refusal of a symbolic link.
    @Test("blame of a link to the denied file gives the refusal of the host")
    func blameOfALinkToTheDeniedFileIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()
        let link = "alias.json"
        try fixture.link(link, to: GitDeniedPathsFixture.deniedFile)

        let result = try await Blame(context: fixture.context).call(arguments: BlameArguments(path: link))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    /// `.` parts resolve before the check.
    @Test("blame of the denied file through a dot part gives the refusal of the host")
    func blameThroughADotPartIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: "./" + GitDeniedPathsFixture.deniedFile))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    /// A `..` part gets no content: the guard refuses it before each other
    /// check.
    @Test("blame of the denied file through a dot-dot part gives the blocked-pattern refusal")
    func blameThroughADotDotPartIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: "\(GitDeniedPathsFixture.secretsFolder)/../\(GitDeniedPathsFixture.deniedFile)"))

        #expect(result.correction?.contains(PathGuard.blockedPatternDescription) == true && result.lines.isEmpty)
    }

    /// A trailing `..` part resolves to its folder before the check: a
    /// folder in the denied folder, then `..`, is the denied folder.
    @Test("log of a trailing dot-dot part in the denied folder gives the refusal of the host")
    func logOfATrailingDotDotPartIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Log(context: fixture.context).call(
            arguments: LogArguments(path: "\(GitDeniedPathsFixture.folderInDeniedFolder)/.."))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    /// `show` of the denied file gives the refusal of the guard, and no
    /// content.
    @Test("show of the denied file gives the refusal of the host")
    func showOfTheDeniedFileIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Show(context: fixture.context).call(
            arguments: ShowArguments(path: GitDeniedPathsFixture.deniedFile, ref: Self.previousRef))

        #expect(DeniedPathsFixture.isDenied(result.correction) && result.content == nil)
    }

    /// `log` of the denied file gives the refusal of the guard.
    @Test("log of the denied file gives the refusal of the host")
    func logOfTheDeniedFileIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Log(context: fixture.context).call(
            arguments: LogArguments(path: GitDeniedPathsFixture.deniedFile))

        #expect(DeniedPathsFixture.isDenied(result.correction) && result.commits.isEmpty)
    }

    /// The file mode of `diff` reads the old side at a ref: the guard refuses
    /// the denied file.
    @Test("diff of the denied file at a ref gives the refusal of the host")
    func diffOfTheDeniedFileAtARefIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()
        let path = GitDeniedPathsFixture.deniedFile

        let result = try await Diff(context: fixture.context).call(
            arguments: DiffArguments(left: "\(path)@\(Self.previousRef)", right: GitDeniedPathsFixture.openFile))

        #expect(DeniedPathsFixture.isDenied(result.correction) && result.changes.isEmpty)
    }

    /// The file mode of `diff` reads a side with no ref in the work folder:
    /// the guard refuses the denied file.
    @Test("diff of the denied file in the work folder gives the refusal of the host")
    func diffOfTheDeniedFileInTheWorkFolderIsRefused() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Diff(context: fixture.context).call(
            arguments: DiffArguments(left: GitDeniedPathsFixture.openFile, right: GitDeniedPathsFixture.deniedFile))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    // MARK: - Lists and patches

    /// `status` names no denied path.
    @Test("status names no denied path")
    func statusNamesNoDeniedPath() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Status(context: fixture.context).call(arguments: StatusArguments())

        #expect(!GitDeniedPathsFixture.namesDeniedPath(result.staged + result.unstaged + result.untracked))
    }

    /// `status` still names the open files that changed.
    @Test("status names the open files that changed")
    func statusNamesTheOpenFiles() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Status(context: fixture.context).call(arguments: StatusArguments())

        #expect(result.unstaged == GitDeniedPathsFixture.openFiles)
    }

    /// A staged rename of the denied file is not in `status`: the file at the
    /// new path holds the content of the denied file.
    @Test("status leaves out a staged rename of the denied file")
    func statusLeavesOutARenameOfTheDeniedFile() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameOfDeniedFile()

        let result = try await Status(context: fixture.context).call(arguments: StatusArguments())

        #expect(
            result.renamed.isEmpty && result.correction == nil
                && !(result.staged + result.unstaged + result.untracked).contains(GitDeniedPathsFixture.renamedFile))
    }

    /// The automatic mode of `diff` gives no change of a staged rename of the
    /// denied file.
    @Test("the automatic diff gives no change of a rename of the denied file")
    func theAutomaticDiffGivesNoChangeOfARenameOfTheDeniedFile() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameOfDeniedFile()

        let result = try await Diff(context: fixture.context).call(arguments: DiffArguments())

        #expect(result.correction == nil && Set(result.changes.map(\.filePath)) == Set(GitDeniedPathsFixture.openFiles))
    }

    /// A staged rename of an open file into the denied folder is not in
    /// `status`: neither its new path nor its old path.
    @Test("status leaves out a staged rename into the denied folder")
    func statusLeavesOutARenameIntoTheDeniedFolder() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameIntoDeniedFolder()

        let result = try await Status(context: fixture.context).call(arguments: StatusArguments())

        #expect(
            result.correction == nil
                && (result.staged + result.unstaged + result.untracked + result.renamed) == [GitDeniedPathsFixture.neighborFile])
    }

    /// A committed rename into the denied folder is not in the files of the
    /// commit, and its patch has no section of it.
    @Test("commit and show leave out a committed rename into the denied folder")
    func commitAndShowLeaveOutACommittedRenameIntoTheDeniedFolder() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameIntoDeniedFolder()
        try fixture.repository.commit(message: "rename")

        let commit = try await Commit(context: fixture.context).call(arguments: CommitArguments())
        let show = try await Show(context: fixture.context).call(arguments: ShowArguments())
        let content = try #require(show.content)

        #expect(
            commit.files.map(\.path) == [GitDeniedPathsFixture.neighborFile] && show.correction == nil
                && !content.contains(GitDeniedPathsFixture.deniedRenameTarget))
    }

    /// The root is a subfolder, and the denied file is outside it. A commit
    /// that moves the denied file into the root is not in the files of the
    /// commit, and the patch of the root has no section of it.
    @Test("a rename from a denied file outside the root is left out of commit and show")
    func aRenameFromOutsideTheRootIsLeftOut() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameOfDeniedFile(to: "\(GitDeniedPathsFixture.subfolder)/\(GitDeniedPathsFixture.renamedFile)")
        try fixture.repository.commit(message: "rename into the root")

        let commit = try await Commit(context: fixture.subfolderContext).call(arguments: CommitArguments())
        let show = try await Show(context: fixture.subfolderContext).call(arguments: ShowArguments())

        #expect(
            commit.correction == nil && commit.files.isEmpty && show.correction == nil
                && !GitDeniedPathsFixture.showsDeniedContent(show.content))
    }

    /// The same rename, staged: `status` of the root does not name it.
    @Test("a staged rename from a denied file outside the root is left out of status")
    func aStagedRenameFromOutsideTheRootIsLeftOutOfStatus() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameOfDeniedFile(to: "\(GitDeniedPathsFixture.subfolder)/\(GitDeniedPathsFixture.renamedFile)")

        let result = try await Status(context: fixture.subfolderContext).call(arguments: StatusArguments())

        #expect(result.correction == nil && result.isClean)
    }

    /// A committed rename of the denied file is not in the files of the
    /// commit, and its patch has no section of it.
    @Test("commit and show leave out a committed rename of the denied file")
    func commitAndShowLeaveOutACommittedRename() async throws {
        let fixture = try GitDeniedPathsFixture()
        try fixture.stageRenameOfDeniedFile()
        try fixture.repository.commit(message: "rename")

        let commit = try await Commit(context: fixture.context).call(arguments: CommitArguments())
        let show = try await Show(context: fixture.context).call(arguments: ShowArguments())

        #expect(
            commit.files.map(\.path) == GitDeniedPathsFixture.openFiles && show.correction == nil
                && !GitDeniedPathsFixture.showsDeniedContent(show.content))
    }

    /// `commit` names no denied path, and its total counts the open files.
    @Test("commit names no denied path")
    func commitNamesNoDeniedPath() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Commit(context: fixture.context).call(arguments: CommitArguments())

        #expect(
            result.files.map(\.path) == GitDeniedPathsFixture.openFiles
                && result.total == GitDeniedPathsFixture.openFiles.count)
    }

    /// `changes` of a range names no denied path.
    @Test("changes of a range names no denied path")
    func changesNamesNoDeniedPath() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Changes(context: fixture.context).call(
            arguments: ChangesArguments(range: Self.lastCommitRange))

        #expect(result.files == GitDeniedPathsFixture.openFiles)
    }

    /// The automatic mode of `diff` gives no change of a denied file.
    @Test("the automatic diff gives no change of a denied file")
    func theAutomaticDiffGivesNoDeniedChange() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Diff(context: fixture.context).call(arguments: DiffArguments())
        let contents = result.changes.flatMap { [$0.beforeContent, $0.afterContent] }

        #expect(
            result.correction == nil && Set(result.changes.map(\.filePath)) == Set(GitDeniedPathsFixture.openFiles)
                && !contents.contains(where: GitDeniedPathsFixture.showsDeniedContent))
    }

    /// `show` of a whole commit gives no section of a denied file.
    @Test("show of a whole commit gives no content of a denied file")
    func showOfAWholeCommitGivesNoDeniedContent() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Show(context: fixture.context).call(arguments: ShowArguments())

        #expect(result.correction == nil && !GitDeniedPathsFixture.showsDeniedContent(result.content))
    }

    /// `show` of a whole commit still gives the sections of the open files.
    @Test("show of a whole commit gives the content of the open files")
    func showOfAWholeCommitGivesTheOpenContent() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Show(context: fixture.context).call(arguments: ShowArguments())

        #expect(result.content?.contains("+\(GitDeniedPathsFixture.openMark) two") == true)
    }

    // MARK: - Open paths

    /// The path next to the denied file is open.
    @Test("blame of the neighbor of the denied file gives its lines")
    func blameOfTheNeighborRuns() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Blame(context: fixture.context).call(
            arguments: BlameArguments(path: GitDeniedPathsFixture.neighborFile))

        #expect(result.correction == nil && result.lines.count == 1)
    }

    /// The folder that holds the denied file is open for `log`.
    @Test("log of the folder that holds the denied file gives its commits")
    func logOfTheSecretsFolderRuns() async throws {
        let fixture = try GitDeniedPathsFixture()

        let result = try await Log(context: fixture.context).call(
            arguments: LogArguments(path: GitDeniedPathsFixture.secretsFolder))

        #expect(result.commits.count == GitDeniedPathsFixture.commitCount)
    }

    // MARK: - No write

    /// No verb of the capability writes. Each verb that names the denied
    /// file, or reads a list that held it, leaves the file and the index as
    /// they were.
    @Test("no verb changes the denied file or the index")
    func noVerbChangesTheDeniedFileOrTheIndex() async throws {
        let fixture = try GitDeniedPathsFixture()
        let before = [try fixture.bytes(of: GitDeniedPathsFixture.deniedFile), try fixture.indexBytes()]

        try await Self.callEachVerb(naming: GitDeniedPathsFixture.deniedFile, in: fixture.context)

        #expect([try fixture.bytes(of: GitDeniedPathsFixture.deniedFile), try fixture.indexBytes()] == before)
    }

    /// The public mount takes the denied paths: the verbs of
    /// `GitCapability(root:deniedPaths:)` refuse the denied file.
    @Test("the verbs of the public capability refuse the denied file")
    func theVerbsOfThePublicCapabilityRefuseTheDeniedFile() async throws {
        let fixture = try GitDeniedPathsFixture()
        let capability = GitCapability(root: fixture.repository.workDirectory, deniedPaths: fixture.deniedPaths)
        let show = try #require(capability.tools.compactMap { $0 as? Show }.first)

        let result = try await show.call(arguments: ShowArguments(path: GitDeniedPathsFixture.deniedFile))

        #expect(DeniedPathsFixture.isDenied(result.correction))
    }

    // MARK: - Helpers

    /// Calls each verb of the capability, each with the path where it takes
    /// one.
    ///
    /// - Parameters:
    ///   - path: The path that each verb names.
    ///   - context: The git context.
    /// - Throws: `CancellationError` when the task is cancelled.
    private static func callEachVerb(naming path: String, in context: GitContext) async throws {
        _ = try await Blame(context: context).call(arguments: BlameArguments(path: path))
        _ = try await Show(context: context).call(arguments: ShowArguments(path: path))
        _ = try await Show(context: context).call(arguments: ShowArguments())
        _ = try await Log(context: context).call(arguments: LogArguments(path: path))
        _ = try await Commit(context: context).call(arguments: CommitArguments())
        _ = try await Status(context: context).call(arguments: StatusArguments())
        _ = try await Branches(context: context).call(arguments: BranchesArguments())
        _ = try await Changes(context: context).call(arguments: ChangesArguments(range: lastCommitRange))
        _ = try await Diff(context: context).call(arguments: DiffArguments())
        _ = try await Diff(context: context).call(arguments: DiffArguments(left: "\(path)@HEAD", right: path))
    }
}
