// `GitCancelTests` — the gate tests of the cancel in the loops of the git
// capability (card `^wr2qbrd`).
//
// A call of `runCode` that ends cancels the task of each inner call. Each loop
// of the git capability over commits, files, lines, or diffs reads that cancel,
// thus the walk stops and does not hold a thread to its end. Each test here
// runs one loop in a task that cancels itself before the loop starts. The
// order is fixed, and no test waits for a time.

import Foundation
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("GitCancelTests", .ownsTemporaryDirectories)
struct GitCancelTests {

    /// The ref of the newest commit.
    private static let headRevision = "HEAD"

    /// The name of the temporary folder of one test. Thus a leaked folder is
    /// traceable to this suite.
    private static let testDirectoryName = "GitCancelTests"

    /// A limit that holds each commit of the histories of the tests.
    private static let wholeHistoryLimit = 10

    // MARK: - The LibGit2 layer

    /// The walk of the log stops at a cancel.
    @Test("the walk of the log stops at a cancel")
    func theWalkOfTheLogStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.log(fromRevision: Self.headRevision, touching: nil, skip: 0, limit: Self.wholeHistoryLimit)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The walk of the log with a path stops at a cancel.
    @Test("the walk of the log with a path stops at a cancel")
    func theWalkOfTheLogWithAPathStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.log(fromRevision: Self.headRevision, touching: "a.txt", skip: 0, limit: Self.wholeHistoryLimit)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The hide callback of the walk hides each commit after a cancel, thus
    /// the first read of a sorted walk ends early.
    @Test("the hide callback hides each commit after a cancel")
    func theHideCallbackHidesEachCommitAfterACancel() async {
        let hidden = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return LibGit2Repository.hidingAfterCancel(nil, nil)
        }.value

        #expect(hidden != 0)
    }

    /// The hide callback of the walk hides no commit with no cancel.
    @Test("the hide callback hides no commit with no cancel")
    func theHideCallbackHidesNoCommitWithNoCancel() {
        #expect(LibGit2Repository.hidingAfterCancel(nil, nil) == 0)
    }

    /// The progress callback of a tree diff stops the diff after a cancel.
    @Test("the progress callback of a tree diff stops it after a cancel")
    func theProgressCallbackOfATreeDiffStopsItAfterACancel() async {
        let status = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return LibGit2Repository.stoppingAfterCancel(nil, nil, nil, nil)
        }.value

        #expect(status == LibGit2.cancelStatus)
    }

    /// The read of the files of a commit stops at a cancel.
    @Test("the read of the files of a commit stops at a cancel")
    func theReadOfTheFilesOfACommitStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.commitDetail(forRevision: Self.headRevision)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The print of the patch of a commit stops at a cancel.
    @Test("the patch of a commit stops at a cancel")
    func thePatchOfACommitStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.commitPatch(forRevision: Self.headRevision, limitedTo: nil, omitting: nil)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the hunks of a blame at a rev stops at a cancel.
    @Test("the hunks of a blame at a rev stop at a cancel")
    func theHunksOfABlameAtARevStopAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.blameLines(atPath: "a.txt", revision: Self.headRevision, lineCount: 1)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the hunks of a blame of the work folder stops at a
    /// cancel.
    @Test("the hunks of a blame of the work folder stop at a cancel")
    func theHunksOfABlameOfTheWorkFolderStopAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.blameLines(atPath: "a.txt", content: Data("3\n".utf8), lineCount: 1)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the entries of the status stops at a cancel.
    @Test("the entries of the status stop at a cancel")
    func theEntriesOfTheStatusStopAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write("changed\n", to: "a.txt")

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in try opened.status() }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the files of a range stops at a cancel.
    @Test("the files of a range stop at a cancel")
    func theFilesOfARangeStopAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.changedPaths(inRange: "HEAD~2..HEAD")
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the local branches stops at a cancel.
    @Test("the local branches stop at a cancel")
    func theLocalBranchesStopAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in try opened.localBranchNames() }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the entries of the index stops at a cancel.
    @Test("the listed files stop at a cancel")
    func theListedFilesStopAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in try opened.listedFiles() }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the files of a diff of a commit stops at a cancel. The
    /// diff is made before the cancel, thus the loop is the first step that
    /// reads it.
    @Test("the loop over the files of a commit diff stops at a cancel")
    func theLoopOverTheFilesOfACommitDiffStopsAtACancel() async throws {
        let outcome = try await Self.inCancelledTaskWithHeadDiff { diff throws(LibGit2Error) in
            try LibGit2Repository.fileStats(in: diff).count
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The line callback of the print of a patch stops the print at a cancel.
    /// The diff is made before the cancel.
    @Test("the print of a patch stops at a cancel")
    func thePrintOfAPatchStopsAtACancel() async throws {
        let outcome = try await Self.inCancelledTaskWithHeadDiff { diff throws(LibGit2Error) in
            try LibGit2Repository.patchText(of: diff, omitting: nil)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the deltas of a diff of a range stops at a cancel. The
    /// diff is made before the cancel.
    @Test("the loop over the paths of a diff stops at a cancel")
    func theLoopOverThePathsOfADiffStopsAtACancel() async throws {
        let outcome = try await Self.inCancelledTaskWithHeadDiff { diff throws(LibGit2Error) in
            try LibGit2Repository.newPaths(of: diff)
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The loop over the candidates of a merge target stops at a cancel.
    @Test("the loop over the candidates of a merge target stops at a cancel")
    func theLoopOverTheCandidatesOfAMergeTargetStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            try opened.branchCommitID(named: TemporaryGitRepository.defaultBranch).map { tip throws(LibGit2Error) in
                try opened.bestCandidate(among: [GitTestHistory.featureBranch], forCommit: tip)
            }
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The walk that counts the commits of a merge target stops at a cancel,
    /// and a cancel is not a count of 0.
    @Test("the count of the commits of a merge target stops at a cancel")
    func theCountOfTheCommitsOfAMergeTargetStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            let base = try opened.branchCommitID(named: GitTestHistory.featureBranch)
            let tip = try opened.branchCommitID(named: TemporaryGitRepository.defaultBranch)
            return try base.flatMap { base throws(LibGit2Error) in
                try tip.map { tip throws(LibGit2Error) in try opened.commitCount(from: base, to: tip) }
            }
        }

        #expect(Self.error(of: outcome) == LibGit2.cancelled)
    }

    /// The hide callback of the walk of a count hides each commit after a
    /// cancel, thus the walk has no commit. The walk from the newest commit
    /// that hides the branch `feature` has one commit with no cancel.
    @Test("the hide callback empties the walk of a count after a cancel")
    func theHideCallbackEmptiesTheWalkOfACountAfterACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let outcome = await Self.inCancelledTask(repository) { opened throws(LibGit2Error) in
            let base = try opened.branchCommitID(named: GitTestHistory.featureBranch)
            let tip = try opened.branchCommitID(named: TemporaryGitRepository.defaultBranch)
            return try base.flatMap { base throws(LibGit2Error) in
                try tip.map { tip throws(LibGit2Error) in
                    try opened.withCountingWalk(from: base, to: tip) { walk throws(LibGit2Error) in
                        try LibGit2Repository.count(of: walk)
                    }
                }
            }
        }

        #expect(outcome == .success(0))
    }

    /// A failure that no callback of the layer made keeps its own code in a
    /// cancelled task: a folder in no repository stays "not found".
    @Test("a folder in no repository stays not found in a cancelled task")
    func aFolderInNoRepositoryStaysNotFoundInACancelledTask() async {
        let isNotFound = await Task {
            let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)
            withUnsafeCurrentTask { $0?.cancel() }
            do throws(LibGit2Error) {
                _ = try LibGit2Repository(discoveringFrom: outside)
                return false
            } catch {
                return error.isNotFound
            }
        }.value

        #expect(isNotFound)
    }

    // MARK: - The callers in Files

    /// A cancel of the git listing of the files is not a failure of the
    /// listing: no `error` log record.
    @Test("a cancelled listing of the files writes no listing failure")
    func aCancelledListingOfTheFilesWritesNoListingFailure() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let root = TestSupport.canonicalDirectory(repository.workDirectory)

        let records = try await TelemetryCapture.run(forbidding: []) { context in
            _ = await Self.collectFilesInCancelledTask(walkRoot: root)
            return LogReadback.records(.fileListingReadFailed, in: context)
        }

        #expect(records.isEmpty)
    }

    /// A cancel of the git listing of the files starts no plain walk of the
    /// folder: the walk gives no file.
    @Test("a cancelled listing of the files starts no plain walk")
    func aCancelledListingOfTheFilesStartsNoPlainWalk() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let root = TestSupport.canonicalDirectory(repository.workDirectory)

        let collected = await Self.collectFilesInCancelledTask(walkRoot: root)

        #expect(collected.isEmpty)
    }

    /// Outside a repository, a cancelled walk writes no listing failure: the
    /// "not found" of libgit2 stays a "not found".
    @Test("a cancelled walk outside a repository writes no listing failure")
    func aCancelledWalkOutsideARepositoryWritesNoListingFailure() async throws {
        let outside = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))

        let records = try await TelemetryCapture.run(forbidding: []) { context in
            _ = await Self.collectFilesInCancelledTask(walkRoot: outside)
            return LogReadback.records(.fileListingReadFailed, in: context)
        }

        #expect(records.isEmpty)
    }

    /// The public listing of a folder gives an empty list in a cancelled
    /// task, as its text says, also for a folder with files.
    @Test("the public listing of a folder is empty in a cancelled task")
    func thePublicListingOfAFolderIsEmptyInACancelledTask() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let root = TestSupport.canonicalDirectory(repository.workDirectory)

        let files = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await FolderFiles.list(in: root)
        }.value

        #expect(files.isEmpty)
    }

    /// The file tree of the files endpoint ends with the cancel, not with a
    /// tree of folders and no file. The toolkit gives the cancel the code
    /// `INTERNAL`.
    @Test("the file tree of the files endpoint ends with the cancel")
    func theFileTreeOfTheFilesEndpointEndsWithTheCancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let root = repository.workDirectory

        let codes = try await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let graph = FilesGraph(context: FileContext(root: root, deniedPaths: .none), folderWatch: .none)
            return try await GraphQLReply.run("{ files { items { path } } }", on: graph).codes
        }.value

        #expect(codes == ["INTERNAL"])
    }

    /// The diffs of the files endpoint end with the cancel, not with
    /// `GIT_FAILED`.
    @Test("the diffs of the files endpoint end with the cancel")
    func theDiffsOfTheFilesEndpointEndWithTheCancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write("changed\n", to: "a.txt")
        let root = TestSupport.canonicalDirectory(repository.workDirectory)

        let isCancellation = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try FilesGraphDiffReader(root: root).diffs()
                return false
            } catch {
                return error is CancellationError
            }
        }.value

        #expect(isCancellation)
    }

    /// The glob and the grep of the files end with the cancel, when the cancel
    /// stopped their git listing.
    @Test("the glob and the grep of the files end with the cancel", arguments: FileSearch.allCases)
    func theGlobAndTheGrepOfTheFilesEndWithTheCancel(_ search: FileSearch) async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let context = FileContext(root: TestSupport.canonicalDirectory(repository.workDirectory), deniedPaths: .none)

        let isCancellation = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await search.call(in: context)
                return false
            } catch {
                return error is CancellationError
            }
        }.value

        #expect(isCancellation)
    }

    /// One search of the files capability that reads the git listing.
    enum FileSearch: CaseIterable, Sendable {
        case glob, grep

        /// Calls the search over a context, and drops its answer.
        ///
        /// - Parameter context: The context of the verb.
        /// - Throws: The error of the verb.
        func call(in context: FileContext) async throws {
            switch self {
            case .glob: _ = try await Glob(context: context).call(arguments: GlobArguments(pattern: "*.txt"))
            case .grep: _ = try await Grep(context: context).call(arguments: GrepArguments(pattern: "1"))
            }
        }
    }

    // MARK: - The automatic diff

    /// The loop of the automatic diff over the files of the status stops at a
    /// cancel. The status is read before the cancel.
    @Test("the loop of the automatic diff over the files stops at a cancel")
    func theLoopOfTheAutomaticDiffOverTheFilesStopsAtACancel() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write("changed\n", to: "a.txt")
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let status = try context.status().get()

        let changes = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return Diff(context: context).automaticChanges(of: status).count
        }.value

        #expect(changes == 0)
    }

    // MARK: - The semantic diff

    /// The loop of the semantic diff over the files stops at a cancel: no
    /// file after the cancel gives a change.
    @Test("the files of the semantic diff stop at a cancel")
    func theFilesOfTheSemanticDiffStopAtACancel() async {
        let changes = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let files = ["a.txt", "b.txt"].map { path in
                SemanticFileChange(
                    filePath: path, status: .modified, oldFilePath: nil, beforeContent: "old\n", afterContent: "new\n")
            }
            return SemanticDiffer.computeSemanticDiff(
                fileChanges: files, registry: ParserRegistry.makeDefault(), commitSHA: nil, author: nil,
                reportsUncoveredLines: true
            ).changes.count
        }.value

        #expect(changes == 0)
    }

    // MARK: - The verbs

    /// Each git verb throws the cancel, and gives no answer, when the task of
    /// its call is cancelled.
    @Test("each git verb throws the cancel", arguments: VerbCall.allCases)
    func eachGitVerbThrowsTheCancel(_ verb: VerbCall) async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write("changed\n", to: "a.txt")
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)

        let isCancellation = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await verb.call(in: context)
                return false
            } catch {
                return error is CancellationError
            }
        }.value

        #expect(isCancellation)
    }

    /// One call of each git verb.
    enum VerbCall: CaseIterable, Sendable {
        case log, commit, show, blame, diff, status, branches, changes

        /// Calls the verb over a context, and drops its answer.
        ///
        /// - Parameter context: The context of the verb.
        /// - Throws: The error of the verb.
        func call(in context: GitContext) async throws {
            switch self {
            case .log: _ = try await Log(context: context).call(arguments: LogArguments())
            case .commit: _ = try await Commit(context: context).call(arguments: CommitArguments())
            case .show: _ = try await Show(context: context).call(arguments: ShowArguments(path: "a.txt"))
            case .blame: _ = try await Blame(context: context).call(arguments: BlameArguments(path: "a.txt"))
            case .diff: _ = try await Diff(context: context).call(arguments: DiffArguments())
            case .status: _ = try await Status(context: context).call(arguments: StatusArguments())
            case .branches: _ = try await Branches(context: context).call(arguments: BranchesArguments())
            case .changes: _ = try await Changes(context: context).call(arguments: ChangesArguments())
            }
        }
    }

    // MARK: - Helpers

    /// Opens a repository and runs one call of the `LibGit2` layer in a task
    /// that cancels itself before the call.
    ///
    /// - Parameters:
    ///   - repository: The repository of the test.
    ///   - body: The call, with the open repository.
    /// - Returns: The value or the error of the call.
    private static func inCancelledTask<Value: Sendable>(
        _ repository: TemporaryGitRepository,
        _ body: @escaping @Sendable (LibGit2Repository) throws(LibGit2Error) -> Value
    ) async -> Result<Value, LibGit2Error> {
        let workDirectory = repository.workDirectory
        return await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return Result { () throws(LibGit2Error) in try body(LibGit2Repository(discoveringFrom: workDirectory)) }
        }.value
    }

    /// Makes a repository, makes the diff of its HEAD, cancels the task, and
    /// runs one call of the `LibGit2` layer with the diff.
    ///
    /// The repository and the diff are not `Sendable`, thus each is made in
    /// the task.
    ///
    /// - Parameter body: The call, with the diff.
    /// - Returns: The value or the error of the call.
    /// - Throws: When the repository or the diff cannot be made.
    private static func inCancelledTaskWithHeadDiff<Value: Sendable>(
        _ body: @escaping @Sendable (OpaquePointer) throws(LibGit2Error) -> Value
    ) async throws -> Result<Value, LibGit2Error> {
        try await Task {
            let (repository, _) = try GitTestHistory.makeThreeCommits()
            return try repository.withHeadDiff { diff in
                withUnsafeCurrentTask { $0?.cancel() }
                return Result { () throws(LibGit2Error) in try body(diff) }
            }
        }.value
    }

    /// Collects the files of a folder, with the git listing, in a task that
    /// cancels itself before the walk.
    ///
    /// - Parameter walkRoot: The canonical folder.
    /// - Returns: The files that the walk gives.
    private static func collectFilesInCancelledTask(walkRoot: URL) async -> [String] {
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await FileWalker.collectFiles(walkRoot: walkRoot, respectGitIgnore: true)
        }.value
    }

    /// The error of an outcome.
    ///
    /// - Parameter outcome: The outcome of a call.
    /// - Returns: The error, or `nil` for a value.
    private static func error<Value>(of outcome: Result<Value, LibGit2Error>) -> LibGit2Error? {
        switch outcome {
        case .success: nil
        case .failure(let error): error
        }
    }
}
