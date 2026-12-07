// `GitCancelTests` — the gate tests of the cancel in the loops of the git
// capability (card `^wr2qbrd`).
//
// A call of `runCode` that ends cancels the task of each inner call. Each loop
// of the git capability over commits, files, lines, or diffs reads that cancel,
// thus the walk stops and does not hold a thread to its end. Each test here
// runs one loop in a task that cancels itself before the loop starts. The
// order is fixed, and no test waits for a time.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("GitCancelTests")
struct GitCancelTests {

    /// The ref of the newest commit.
    private static let headRevision = "HEAD"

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
            try opened.commitPatch(forRevision: Self.headRevision, limitedTo: nil)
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
        let context = GitContext(root: repository.workDirectory)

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
