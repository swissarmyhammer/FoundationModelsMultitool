// `GitLogTests` — the behavioral suite of the `tools.git.log` verb.
//
// The suite makes `LogArguments` with the memberwise initializer and calls the
// `Log` verb directly, the way `GitBlameTests` calls its verb. Each test makes
// its own temporary repository, thus the tests are independent and they run in
// parallel safely.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `tools.git.log` verb (task `^w0yeya3`).
///
/// The card names each case: no arguments, `limit`, `path`, a branch, and an
/// unknown ref. The default limit, a limit out of range, a path in a root in
/// a subfolder, a path outside the root, and a root in no repository are here
/// too. Most tests read the history of `GitTestHistory.makeThreeCommits()`.
/// Task `^5a8vaqk` adds a path in a folder that a later commit removed, and
/// such a path outside the root.
@Suite("GitLogTests", .ownsTemporaryDirectories)
struct GitLogTests {

    /// The name of the temporary folder of one test. Thus a leaked folder is
    /// traceable to this suite.
    private static let testDirectoryName = "GitLogTests"

    /// The name that `TemporaryGitRepository` records on each commit.
    private static let commitAuthor = "Test"

    /// The number of hex characters in a short sha.
    private static let shortShaLength = 7

    /// The number of words of a text that does not fit in ``smallRoom``.
    private static let longTextWords = 400

    /// A text budget, in UTF-16 units, that holds one short commit and not a
    /// text of ``longTextWords`` words.
    private static let smallRoom = 600

    /// The number of commits on each page of a paged read.
    private static let pageSize = 2

    // MARK: - Commits

    /// With no argument, the log gives each commit of HEAD, newest first, with
    /// the sha, the short sha, the author, the ISO 8601 date, and the subject.
    @Test("log with no argument gives each commit of HEAD newest first")
    func logWithNoArgumentGivesEachCommitOfHeadNewestFirst() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none))

        #expect(result.correction == nil)
        #expect(!result.isCapped)
        #expect(result.commits.map(\.sha) == shas.reversed())
        #expect(result.commits.map(\.shortSha) == shas.reversed().map { String($0.prefix(Self.shortShaLength)) })
        #expect(result.commits.map(\.subject) == ["third", "second", "first"])
        #expect(result.commits.allSatisfy { $0.author == Self.commitAuthor })
        let date = try #require(result.commits.first?.date)
        #expect((try? Date.ISO8601FormatStyle().parse(date)) != nil, "date was: \(date)")
    }

    /// A limit below the length of the history gives the newest commits, and
    /// `isCapped` says that more commits stand behind them.
    @Test("a limit gives the newest commits and says that the cap cut the log")
    func aLimitGivesTheNewestCommitsAndSaysThatTheCapCutTheLog() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), limit: 2)

        #expect(result.correction == nil)
        #expect(result.isCapped)
        #expect(result.commits.map(\.sha) == Array(shas.reversed().prefix(2)))
    }

    /// With no limit, the log gives a page of the size of `ListPaging`: the
    /// decision of the user of 2026-12-07 (card `01M988B2M8R3ZCWRV2Z9W21DQJ`).
    @Test("with no limit the log gives a page of the size of ListPaging")
    func withNoLimitTheLogGivesAPageOfTheSizeOfListPaging() async throws {
        let repository = try TemporaryGitRepository()
        for number in 0...ListPaging.defaultSize {
            try repository.write("\(number)\n", to: "a.txt")
            try repository.commit(message: "commit \(number)")
        }

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none))

        #expect(result.isCapped)
        #expect(result.commits.count == ListPaging.defaultSize)
    }

    /// A path keeps only the commits that change that path.
    @Test("a path keeps only the commits that change it")
    func aPathKeepsOnlyTheCommitsThatChangeIt() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), path: "a.txt")

        #expect(result.correction == nil)
        #expect(result.commits.map(\.sha) == [shas[2], shas[0]])
    }

    /// A path whose folder a later commit removed keeps the commits that
    /// change it, the removal too. The absent folder is not a correction,
    /// for the file and for the folder itself.
    @Test("a path whose folder a later commit removed keeps the commits that change it")
    func aPathWhoseFolderALaterCommitRemovedKeepsTheCommitsThatChangeIt() async throws {
        let (repository, shas) = try GitTestHistory.makeRemovedFolder(firstText: "1\n", secondText: "2\n")
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)

        for path in [GitTestHistory.removedFolderFile, GitTestHistory.removedFolder] {
            let result = try await Self.log(in: context, path: path)

            #expect(result.correction == nil, "path: \(path)")
            #expect(result.commits.map(\.sha) == shas.reversed(), "path: \(path)")
        }
    }

    /// A path in a root in a subfolder is relative to that root.
    @Test("a path in a root in a subfolder is relative to that root")
    func aPathInARootInASubfolderIsRelativeToThatRoot() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()
        let root = repository.workDirectory.appendingPathComponent("src", isDirectory: true)

        let result = try await Self.log(in: GitContext(root: root, deniedPaths: .none), path: "b.txt")

        #expect(result.correction == nil)
        #expect(result.commits.map(\.sha) == [shas[1]])
    }

    /// A branch name starts the log at the commit of that branch.
    @Test("a branch name starts the log at that branch")
    func aBranchNameStartsTheLogAtThatBranch() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(
            in: GitContext(root: repository.workDirectory, deniedPaths: .none), ref: GitTestHistory.featureBranch)

        #expect(result.correction == nil)
        #expect(result.commits.map(\.sha) == [shas[1], shas[0]])
    }

    // MARK: - Pages

    /// The largest integer is a limit, not a crash: the log gives each
    /// commit. The walk does not add 1 to the limit.
    @Test("the largest integer as limit gives each commit")
    func theLargestIntegerAsLimitGivesEachCommit() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), limit: Int.max)

        #expect(result.commits.map(\.sha) == shas.reversed())
    }

    /// The pages of a merge history hold each commit one time, in the order
    /// of one log of each commit. The old way to read on, the sha of the last
    /// commit as ref, loses the commits of the other branch of the merge.
    @Test("the pages of a merge history hold each commit")
    func thePagesOfAMergeHistoryHoldEachCommit() async throws {
        let (repository, shas) = try GitTestHistory.makeMergeHistory()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let whole = try await Self.log(in: context, limit: shas.count)
        let first = try await Self.log(in: context, limit: Self.pageSize)
        let lastOfFirstPage = try #require(first.commits.last?.sha)
        let oldWay = try await Self.log(in: context, ref: lastOfFirstPage, limit: shas.count)
        try #require(
            Set(first.commits.map(\.sha) + oldWay.commits.map(\.sha)) != Set(shas),
            "the fixture must be a history where the old way loses commits")

        let pages = try await Self.allPages(in: context, path: nil)

        #expect(pages == whole.commits.map(\.sha))
    }

    /// For each page size, with and without a path, the pages of a merge
    /// history are the one walk of the whole log, and no commit comes two
    /// times.
    @Test(
        "the pages of a merge history of each size are the one walk with no commit two times",
        arguments: [1, 2, 3], [nil, "a.txt"] as [String?])
    func thePagesOfAMergeHistoryOfEachSizeAreTheOneWalk(size: Int, path: String?) async throws {
        let (repository, _) = try GitTestHistory.makeMergeHistory()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let whole = try await Self.log(in: context, path: path, limit: Int.max)

        let pages = try await Self.allPages(in: context, path: path, size: size)

        #expect(pages == whole.commits.map(\.sha))
        #expect(Set(pages).count == pages.count)
    }

    /// With no path, the first page gives the number of commits of the whole
    /// log as `total`.
    @Test("with no path the first page gives the total of the log")
    func withNoPathTheFirstPageGivesTheTotalOfTheLog() async throws {
        let (repository, shas) = try GitTestHistory.makeMergeHistory()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), limit: Self.pageSize)

        #expect(result.total == shas.count)
    }

    /// With no path, the last page gives the same `total` as the first page.
    @Test("with no path the last page gives the total of the log")
    func withNoPathTheLastPageGivesTheTotalOfTheLog() async throws {
        let (repository, shas) = try GitTestHistory.makeMergeHistory()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        var page = try await Self.log(in: context, limit: Self.pageSize)
        while let cursor = page.nextCursor {
            page = try await Self.log(in: context, limit: Self.pageSize, cursor: cursor)
        }

        #expect(page.total == shas.count)
    }

    /// A skip after the end of the log gives no commit, and `total` is still
    /// the number of commits of the whole log.
    @Test("a skip after the end gives the total of the log")
    func aSkipAfterTheEndGivesTheTotalOfTheLog() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), skip: shas.count + 1)

        #expect(result.total == shas.count)
    }

    /// With a path, `total` is null: the count would read the diff of each
    /// commit of the history.
    @Test("with a path the total is null")
    func withAPathTheTotalIsNull() async throws {
        let (repository, _) = try GitTestHistory.makeMergeHistory()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), path: "a.txt", limit: 1)

        #expect(result.total == nil)
    }

    /// The next page starts after the last commit of the page before: no
    /// commit comes two times.
    @Test("the next page does not repeat the last commit")
    func theNextPageDoesNotRepeatTheLastCommit() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let first = try await Self.log(in: context, limit: 1)

        let second = try await Self.log(in: context, limit: 1, cursor: first.nextCursor)

        #expect(second.commits.map(\.sha) == [shas[1]])
    }

    /// The last page has no next cursor.
    @Test("the last page has no next cursor")
    func theLastPageHasNoNextCursor() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), limit: shas.count)

        #expect(result.nextCursor == nil)
    }

    /// A skip leaves out that number of commits from the start of the log.
    @Test("a skip leaves out the newest commits")
    func aSkipLeavesOutTheNewestCommits() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), skip: 1)

        #expect(result.commits.map(\.sha) == [shas[1], shas[0]])
    }

    /// A skip after the end of the history gives no commit, no cut, and no
    /// next cursor. It is not a correction.
    @Test("a skip after the end gives no commit")
    func aSkipAfterTheEndGivesNoCommit() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), skip: shas.count + 1)

        #expect(result.correction == nil)
        #expect(result.commits.isEmpty)
        #expect(!result.isCapped)
        #expect(result.nextCursor == nil)
    }

    /// With a path, the skip counts only the commits that pass the path
    /// filter.
    @Test("with a path the skip counts only the commits that change it")
    func withAPathTheSkipCountsOnlyTheCommitsThatChangeIt() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(
            in: GitContext(root: repository.workDirectory, deniedPaths: .none), path: "a.txt", skip: 1, limit: 1)

        #expect(result.commits.map(\.sha) == [shas[0]])
    }

    /// With a path, the pages hold the commits that change the path, each
    /// one time.
    @Test("with a path the pages hold each commit that changes it")
    func withAPathThePagesHoldEachCommitThatChangesIt() async throws {
        let (repository, shas) = try GitTestHistory.makeMergeHistory()

        let pages = try await Self.allPages(in: GitContext(root: repository.workDirectory, deniedPaths: .none), path: "a.txt", size: 1)

        #expect(pages == [shas[2], shas[1], shas[0]])
    }

    /// A commit between two calls does not move the pages: the cursor holds
    /// the commit that the ref named at the first call.
    @Test("a commit between two calls does not move the pages")
    func aCommitBetweenTwoCallsDoesNotMoveThePages() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let first = try await Self.log(in: context, ref: "HEAD", limit: 1)
        try repository.write("4\n", to: "a.txt")
        try repository.commit(message: "fourth")

        let second = try await Self.log(in: context, limit: 1, cursor: first.nextCursor)

        #expect(second.commits.map(\.sha) == [shas[1]])
    }

    /// A page that does not fit in the budget of a direct call gives the
    /// commits that fit, and the cursor names the first commit that was cut.
    @Test("a page that does not fit gives the commits that fit and the cursor of the first cut commit")
    func aPageThatDoesNotFitGivesTheCommitsThatFit() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let twoCommits = try await Self.log(in: context, limit: 2)
        let room = twoCommits.generatedContent.jsonString.utf16.count

        // The folder of the session is the git root.
        let result = try await withModelTextBudget(.units(room), workingDirectory: repository.workDirectory) {
            try await Self.log(in: context, limit: shas.count)
        }

        #expect(result.commits.map(\.sha) == twoCommits.commits.map(\.sha))
        #expect(result.nextCursor == twoCommits.nextCursor)
        #expect(result.isCapped)
    }

    // MARK: - Corrections

    /// A cursor that is not a cursor of the log is a correction.
    @Test("a wrong cursor is a correction")
    func aWrongCursorIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), cursor: "not a cursor")

        try Self.expectCorrection(result, contains: "is not a cursor of this list")
    }

    /// A cursor with a skip in the same call is a correction: the cursor
    /// holds the place of the next page.
    @Test("a cursor with a skip is a correction")
    func aCursorWithASkipIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let first = try await Self.log(in: context, skip: 1, limit: 1)

        let result = try await Self.log(in: context, skip: 1, limit: 1, cursor: first.nextCursor)

        try Self.expectCorrection(result, contains: "give it with no `skip`")
    }

    /// A first commit whose subject alone does not fit in the budget of a
    /// direct call gives the subject cut with a mark.
    @Test("a commit whose subject does not fit gives the subject cut with a mark")
    func aCommitWhoseSubjectDoesNotFitGivesTheSubjectCutWithAMark() async throws {
        let repository = try TemporaryGitRepository()
        try repository.write("a\n", to: "a.txt")
        try repository.commit(message: String(repeating: "word ", count: Self.longTextWords))

        // The folder of the session is the git root.
        let result = try await withModelTextBudget(.units(Self.smallRoom), workingDirectory: repository.workDirectory) {
            try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none))
        }

        let subject = try #require(result.commits.first?.subject)
        #expect(shownPart(of: subject) != nil, "subject was: \(subject)")
    }

    /// A cursor with a ref in the same call is a correction: the cursor holds
    /// the start of the log.
    @Test("a cursor with a ref is a correction")
    func aCursorWithARefIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let context = GitContext(root: repository.workDirectory, deniedPaths: .none)
        let first = try await Self.log(in: context, limit: 1)

        let result = try await Self.log(in: context, ref: "HEAD", limit: 1, cursor: first.nextCursor)

        try Self.expectCorrection(result, contains: "cursor")
    }

    /// A ref that names no commit is a correction that names the ref.
    @Test("an unknown ref is a correction")
    func anUnknownRefIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(in: GitContext(root: repository.workDirectory, deniedPaths: .none), ref: "no-such-ref")

        try Self.expectCorrection(result, contains: "no-such-ref")
    }

    /// A limit below 1 is a correction that names the minimum, the same rule
    /// as the `limit` of `tools.files.read`.
    @Test("a limit below 1 is a correction")
    func aLimitBelowOneIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(
            in: GitContext(root: repository.workDirectory, deniedPaths: .none), limit: LogArguments.minimumLimit - 1)

        try Self.expectCorrection(result, contains: "`limit` parameter must be a commit count of 1 or more")
    }

    /// A skip below 0 is a correction that names the minimum.
    @Test("a skip below 0 is a correction")
    func aSkipBelowZeroIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let result = try await Self.log(
            in: GitContext(root: repository.workDirectory, deniedPaths: .none), skip: LogArguments.minimumSkip - 1)

        try Self.expectCorrection(result, contains: "`skip` parameter must be a commit count of 0 or more")
    }

    /// A path outside the root goes through the path guard of the context,
    /// and the refusal of the guard comes back as the correction.
    @Test("a path outside the root is a correction")
    func aPathOutsideTheRootIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let context = GitContext(root: repository.workDirectory.appendingPathComponent("src", isDirectory: true), deniedPaths: .none)
        let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)

        for path in ["../a.txt", outside.path] {
            let result = try await Self.log(in: context, path: path)

            let refusal = try #require(throws: PathViolation.self) {
                try context.pathGuard.validatePath(path).get()
            }
            try Self.expectCorrection(result, contains: refusal.message)
        }
    }

    /// A path outside the root is a correction also when its folders are
    /// absent: a removed folder of the repository above a root in a
    /// subfolder, and an absent folder in another folder.
    @Test("a path in an absent folder outside the root is a correction")
    func aPathInAnAbsentFolderOutsideTheRootIsACorrection() async throws {
        let (repository, _) = try GitTestHistory.makeRemovedFolder(firstText: "1\n", secondText: "2\n")
        let context = GitContext(
            root: repository.workDirectory.appendingPathComponent(GitTestHistory.keptFolder, isDirectory: true),
            deniedPaths: .none)
        let removedFile = repository.workDirectory.appendingPathComponent(
            GitTestHistory.removedFolderFile, isDirectory: false)
        let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)
        let outsideFile = outside.appendingPathComponent("gone/x.txt", isDirectory: false)

        for path in [removedFile.path, outsideFile.path] {
            let result = try await Self.log(in: context, path: path)

            let refusal = try #require(throws: PathViolation.self) {
                try context.pathGuard.validatePath(path, absentFolders: .accepted).get()
            }
            #expect(refusal.message.contains("outside workspace"))
            try Self.expectCorrection(result, contains: refusal.message)
        }
    }

    /// A root in no repository is a correction.
    @Test("a root in no repository is a correction")
    func aRootInNoRepositoryIsACorrection() async throws {
        let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)

        let result = try await Self.log(in: GitContext(root: outside, deniedPaths: .none))

        try Self.expectCorrection(result, contains: "not in a git repository")
    }

    // MARK: - Helpers

    /// Calls the `tools.git.log` verb over a context.
    ///
    /// - Parameters:
    ///   - context: The context of the verb.
    ///   - ref: The ref, or `nil` for the default.
    ///   - path: The path, or `nil` for each commit.
    ///   - skip: The skip, or `nil` for none.
    ///   - limit: The limit, or `nil` for the default.
    ///   - cursor: The cursor of a page before, or `nil`.
    /// - Returns: The result of the verb.
    private static func log(
        in context: GitContext,
        ref: String? = nil,
        path: String? = nil,
        skip: Int? = nil,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> LogResult {
        try await Log(context: context).call(
            arguments: LogArguments(ref: ref, path: path, skip: skip, limit: limit, cursor: cursor))
    }

    /// Reads each page of the log from HEAD, as the result of each page tells
    /// the next call.
    ///
    /// - Parameters:
    ///   - context: The context of the verb.
    ///   - path: The path, or `nil` for each commit.
    ///   - size: The number of commits on each page.
    /// - Returns: The shas of all pages, in order.
    private static func allPages(
        in context: GitContext, path: String?, size: Int = pageSize
    ) async throws -> [String] {
        var page = try await log(in: context, path: path, limit: size)
        var shas = page.commits.map(\.sha)
        while let cursor = page.nextCursor {
            page = try await log(in: context, path: path, limit: size, cursor: cursor)
            shas += page.commits.map(\.sha)
        }
        return shas
    }

    /// Expects that `result` is a correction that holds `fragment`, with no
    /// commit and no cap.
    ///
    /// - Parameters:
    ///   - result: The result of the verb.
    ///   - fragment: Text that the correction must hold.
    /// - Throws: When the result has no correction.
    private static func expectCorrection(_ result: LogResult, contains fragment: String) throws {
        let correction = try #require(result.correction)
        #expect(correction.contains(fragment), "correction was: \(correction)")
        #expect(result.commits.isEmpty)
        #expect(!result.isCapped)
        #expect(result.nextCursor == nil)
    }
}
