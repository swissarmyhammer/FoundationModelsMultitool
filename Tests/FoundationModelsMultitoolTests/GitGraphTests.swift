// `GitGraphTests` — the behavioral suite of the `git` GraphQL endpoint
// (task `^21ch58j`).
//
// Each test makes its own temporary git repository with the shared histories
// of `GitTestHistory`, and reads it through the endpoint. No test starts the
// `git` program, reads a clock, or waits for time to pass.

import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the `git` GraphQL endpoint: the graph of the commits,
/// the branches, the changes, the blame, the diff and the status, the pages
/// and the error codes.
@Suite("GitGraphTests", .ownsTemporaryDirectories)
struct GitGraphTests {

    // MARK: - Constants

    /// The name of each temporary folder of a test. Thus a leaked folder is
    /// traceable to this suite.
    private static let testDirectoryName = "GitGraphTests"

    /// The name of the golden file of the schema, under
    /// `Tests/FoundationModelsMultitoolTests/Goldens`.
    private static let goldenFileName = "git.graphql"

    /// The file that each commit of the three-commit history changes.
    private static let firstFile = "a.txt"

    /// The file that the second commit of the three-commit history adds.
    private static let secondFile = "src/b.txt"

    /// The file that a test adds to the work tree and does not commit.
    private static let untrackedFile = "new.txt"

    /// The text of ``untrackedFile``.
    private static let untrackedText = "new\n"

    /// A branch that a test makes at HEAD, and commits on.
    private static let topicBranch = "topic"

    /// A ref that names no commit.
    private static let unknownRef = "no-such-ref"

    /// A path outside the session folder.
    private static let outsidePath = "../outside.txt"

    /// The subjects of the three-commit history, newest first.
    private static let subjectsNewestFirst = ["third", "second", "first"]

    /// The size of the first page of a test that reads two pages.
    private static let pageSize = 2

    /// The number of local branches of the three-commit history: the branch
    /// of HEAD and ``GitTestHistory/featureBranch``.
    private static let historyBranchCount = 2

    /// The selection of each commit that a test reads.
    private static let commitSelection = "{ id sha shortSha author date subject message parents { sha } }"

    // MARK: - Schema

    /// Each type, field, argument and input field of the schema has a
    /// description, because a client learns the schema with introspection.
    @Test("each part of the schema has a description")
    func eachPartOfTheSchemaHasADescription() throws {
        let undescribed = try GraphQLSchemaDescriptions.undescribed(in: buildSchema(source: Self.makeGraph().schema))

        #expect(undescribed.isEmpty, "undescribed: \(undescribed)")
    }

    /// The SDL schema is the schema in the golden file.
    @Test("the schema matches the golden file")
    func theSchemaMatchesTheGoldenFile() throws {
        let goldenFile = RepositoryFile.root
            .appendingPathComponent("Tests/FoundationModelsMultitoolTests/Goldens")
            .appendingPathComponent(Self.goldenFileName)

        let problems = GraphQLSchemaGolden.problems(of: try Self.makeGraph().schema, against: goldenFile)

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    /// The endpoint has the name `git` and the session-folder scope.
    @Test("the endpoint is git, with the session-folder scope")
    func theEndpointIsGitWithTheSessionFolderScope() throws {
        let graph = try Self.makeGraph()

        #expect(graph.endpointDescription.name == GitGraph.endpointName && graph.scope == .sessionFolder)
    }

    /// The endpoint obeys the conventions of the Extras endpoints, rule 9
    /// (the change feed) too, with no exception. The endpoint has a folder
    /// watcher, so its feed runs.
    @Test("the endpoint conforms to the conventions")
    func theEndpointConformsToTheConventions() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let watcher = FolderWatcher(events: GivenFolderEvents(), clock: GivenClock())

        let problems = await GraphQLEndpointConformance.problems(
            of: GitGraph(root: repository.workDirectory, folderWatch: .watcher(watcher)), scope: .sessionFolder,
            codes: GitGraphError.codes)
        // The repository deletes its folder when it goes, thus it stays to the end of the check.
        withExtendedLifetime(repository) {}

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    /// Git is a GraphQL group only: the capability gives no tool, so no
    /// `tools.git.*` verb renders (`GraphQLGraphGroupTests` checks the group).
    @Test("the git capability gives no tool")
    func theGitCapabilityGivesNoTool() throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        #expect(GitCapability(root: repository.workDirectory).tools.isEmpty)
    }

    // MARK: - Commits

    /// `commit(ref:)` gives the commit of the ref, with its facts.
    @Test("commit gives the commit of the ref")
    func commitGivesTheCommitOfTheRef() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object(
            "{ commit(ref: \"HEAD\") \(Self.commitSelection) }", key: "commit", in: repository)

        #expect(commit["sha"] as? String == shas[2] && commit["subject"] as? String == "third")
    }

    /// The parents of a commit are commits of the graph.
    @Test("the parents of a commit are its parent commits")
    func theParentsOfACommitAreItsParentCommits() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object(
            "{ commit(ref: \"HEAD\") { parents { sha subject } } }", key: "commit", in: repository)
        let parents = try #require(commit["parents"] as? [[String: Any]])

        #expect(parents.map { $0["sha"] as? String } == [shas[1]])
    }

    /// A ref that names no commit gives `null`, and no error.
    @Test("commit gives null for a ref that names no commit")
    func commitGivesNullForAnUnknownRef() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ commit(ref: \"\(Self.unknownRef)\") { sha } }", in: repository)

        #expect(reply.codes.isEmpty && reply.isNull("commit"), "errors: \(reply.messages)")
    }

    /// `sha` is a name of the parameter `ref` of the git verbs only: a
    /// document is strict, so the endpoint refuses it.
    @Test("commit refuses sha with a correction that names ref")
    func commitRefusesSha() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ commit(sha: \"\(shas[0])\") { subject } }", in: repository)

        #expect(reply.refusesWrongName(correctingTo: "ref"), "errors: \(reply.messages)")
    }

    /// `getCommit` is the old long name of `commit`: a document is strict, so
    /// the endpoint refuses it.
    @Test("getCommit is refused with a correction that names commit")
    func getCommitIsRefused() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ getCommit(ref: \"HEAD\") { sha } }", in: repository)

        #expect(reply.refusesWrongName(correctingTo: "commit"), "errors: \(reply.messages)")
    }

    /// `commits` gives the commits that the ref reaches, newest first.
    @Test("commits gives the history newest first")
    func commitsGivesTheHistoryNewestFirst() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object("{ commits { items { subject } nextCursor } }", key: "commits", in: repository)

        #expect(Self.subjects(of: page) == Self.subjectsNewestFirst)
    }

    /// `log`, the word of `git log`, is the same field as `commits` (default24b django__django-14580).
    @Test("log gives the same history as commits")
    func logGivesTheHistoryAsCommits() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object("{ log { items { subject } nextCursor } }", key: "log", in: repository)

        #expect(Self.subjects(of: page) == Self.subjectsNewestFirst)
    }

    /// `show(id:)`, the word of `git show` and the standard show of a group, gives the commit of the ref, and `id`
    /// is the same argument as `ref` of `commit`
    /// (default24b django__django-14667).
    @Test("show and commit(id:) give the commit of a ref")
    func showAndIdGiveTheCommit() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let shown = try await Self.object("{ show(id: \"HEAD\") { subject } }", key: "show", in: repository)
        let byID = try await Self.object("{ commit(id: \"HEAD\") { subject } }", key: "commit", in: repository)

        #expect(shown["subject"] as? String == Self.subjectsNewestFirst.first)
        #expect(byID["subject"] as? String == Self.subjectsNewestFirst.first)
    }

    /// `oid`, the word of GitHub's API, is the same field as `sha` (default24b django__django-14855).
    @Test("oid is the full sha of a commit")
    func oidIsTheSha() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object("{ commit(ref: \"HEAD\") { oid sha } }", key: "commit", in: repository)

        #expect(commit["oid"] as? String == commit["sha"] as? String)
        #expect(shas.contains(commit["oid"] as? String ?? ""))
    }

    /// `summary`, the word of a one-line message, is the same field as `subject` (default24b django__django-14997).
    @Test("summary is the subject of a commit")
    func summaryIsTheSubject() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object("{ commit(ref: \"HEAD\") { summary } }", key: "commit", in: repository)

        #expect(commit["summary"] as? String == Self.subjectsNewestFirst.first)
    }

    /// `git log --grep` (default24b django__django-14915).
    @Test("commits with message gives only the commits whose message has the text, with no case, and pages them")
    func commitsWithMessageFilters() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object(
            "{ commits(message: \"IR\") { items { subject } total } }", key: "commits", in: repository)
        let firstPage = try await Self.object(
            "{ commits(message: \"ir\", first: 1) { items { subject } nextCursor } }", key: "commits", in: repository)
        let cursor = try #require(firstPage["nextCursor"] as? String)
        let nextPage = try await Self.object(
            "{ commits(message: \"ir\", first: 1, after: \"\(cursor)\") { items { subject } } }", key: "commits",
            in: repository)

        #expect(Self.subjects(of: page) == ["third", "first"])
        #expect(page["total"] is NSNull)
        #expect(Self.subjects(of: firstPage) == ["third"])
        #expect(Self.subjects(of: nextPage) == ["first"])
    }

    /// A `commit` call with no ref and no id gives INVALID_GIT_REQUEST that names `ref`.
    @Test("commit with no ref and no id gives INVALID_GIT_REQUEST")
    func commitWithNoRefIsRefused() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ commit { subject } }", in: repository)

        #expect(reply.codes == ["INVALID_GIT_REQUEST"], "codes: \(reply.codes)")
        #expect(reply.messages.first?.contains("ref") == true, "messages: \(reply.messages)")
    }

    /// The cursor of a page of `commits` reads the next page.
    @Test("the cursor of commits reads the next page")
    func theCursorOfCommitsReadsTheNextPage() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let first = try await Self.object(
            "{ commits(first: \(Self.pageSize)) { items { subject } nextCursor } }", key: "commits", in: repository)
        let cursor = try #require(first["nextCursor"] as? String)

        let second = try await Self.object(
            "{ commits(first: \(Self.pageSize), after: \"\(cursor)\") { items { subject } nextCursor } }",
            key: "commits", in: repository)

        #expect(Self.subjects(of: first) + Self.subjects(of: second) == Self.subjectsNewestFirst)
    }

    /// A path keeps only the commits that change the file at the path.
    @Test("commits with a path gives the commits of that file")
    func commitsWithAPathGivesTheCommitsOfThatFile() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object(
            "{ commits(path: \"\(Self.secondFile)\") { items { subject } } }", key: "commits", in: repository)

        #expect(Self.subjects(of: page) == ["second"])
    }

    /// With no path, `commits` gives the number of commits of the whole log as
    /// `total`, as `tools.git.log` does.
    @Test("commits with no path gives the total of the log")
    func commitsWithNoPathGivesTheTotalOfTheLog() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object(
            "{ commits(first: \(Self.pageSize)) { total } }", key: "commits", in: repository)

        #expect(page["total"] as? Int == shas.count)
    }

    /// With a path, `commits` gives a null `total`.
    @Test("commits with a path gives a null total")
    func commitsWithAPathGivesANullTotal() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object(
            "{ commits(path: \"\(Self.secondFile)\") { total } }", key: "commits", in: repository)

        #expect(page["total"] is NSNull)
    }

    /// A page size below one gives `INVALID_PAGE_SIZE`.
    @Test("commits with first 0 gives INVALID_PAGE_SIZE")
    func commitsWithFirstZeroGivesInvalidPageSize() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ commits(first: 0) { nextCursor } }", in: repository)

        #expect(reply.codes == [PageError.pageSizeBelowOne.code])
    }

    /// A text that is not a cursor gives `INVALID_CURSOR`.
    @Test("commits with a text that is no cursor gives INVALID_CURSOR")
    func commitsWithNoCursorGivesInvalidCursor() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ commits(after: \"no cursor\") { nextCursor } }", in: repository)

        #expect(reply.codes == [PageError.invalidCursor.code])
    }

    /// The files of a commit are the files that it changed.
    @Test("the files of a commit are the files that it changed")
    func theFilesOfACommitAreTheFilesThatItChanged() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object(
            "{ commit(ref: \"HEAD\") { files { items { path status additions deletions } nextCursor } } }",
            key: "commit", in: repository)
        let files = try #require((commit["files"] as? [String: Any])?["items"] as? [[String: Any]])

        #expect(files.map { "\($0["path"] ?? ""):\($0["status"] ?? "")" } == ["\(Self.firstFile):MODIFIED"])
    }

    /// The files of a commit give the number of files of the commit as
    /// `total`, as `tools.git.commit` does: also the files after a page that
    /// is smaller than the commit.
    @Test("the files of a commit give the total of the files")
    func theFilesOfACommitGiveTheTotalOfTheFiles() async throws {
        let repository = try TemporaryGitRepository()
        let paths = ["a.txt", "b.txt", "c.txt"]
        for path in paths {
            try repository.write("\(path)\n", to: path)
        }
        try repository.commit(message: "three files")

        let commit = try await Self.object(
            "{ commit(ref: \"HEAD\") { files(first: 1) { total } } }", key: "commit", in: repository)

        #expect((commit["files"] as? [String: Any])?["total"] as? Int == paths.count)
    }

    /// The diff of a commit is the unified diff against its first parent.
    @Test("the diff of a commit is its unified diff")
    func theDiffOfACommitIsItsUnifiedDiff() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object("{ commit(ref: \"HEAD\") { diff } }", key: "commit", in: repository)
        let diff = try #require(commit["diff"] as? String)

        #expect(diff.contains("-1\n+3\n"), "diff: \(diff)")
    }

    /// The blame of a commit names the commit that last changed each line,
    /// as a commit of the graph.
    @Test("the blame of a commit points each line to a commit")
    func theBlameOfACommitPointsEachLineToACommit() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let commit = try await Self.object(
            "{ commit(ref: \"\(shas[1])\") { blame(path: \"\(Self.firstFile)\") { lines { line state commit { sha } } } } }",
            key: "commit", in: repository)
        let lines = try #require((commit["blame"] as? [String: Any])?["lines"] as? [[String: Any]])

        #expect(lines.map { ($0["commit"] as? [String: Any])?["sha"] as? String } == [shas[0]])
    }

    // MARK: - Branches

    /// `branches` gives the local branches in name order, with the current
    /// branch marked.
    @Test("branches gives the local branches in name order")
    func branchesGivesTheLocalBranchesInNameOrder() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let page = try await Self.object(
            "{ branches { items { name isCurrent isMain } } }", key: "branches", in: repository)
        let items = try #require(page["items"] as? [[String: Any]])

        #expect(
            items.map { "\($0["name"] ?? ""):\($0["isCurrent"] as? Bool ?? false):\($0["isMain"] as? Bool ?? false)" }
                == ["\(GitTestHistory.featureBranch):false:false", "\(TemporaryGitRepository.defaultBranch):true:true"])
    }

    /// The pages of `branches` follow the conventions of a list.
    @Test("the pages of branches conform")
    func thePagesOfBranchesConform() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        for index in 0..<(GraphQLPageConformance.itemCount - Self.historyBranchCount) {
            try repository.createBranch(named: "branch-\(index)")
        }

        let problems = await GraphQLPageConformance.problems(
            ofList: "branches", on: GitGraph(root: repository.workDirectory))

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    /// A branch points to the commit at its tip.
    @Test("a branch points to its commit")
    func aBranchPointsToItsCommit() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let branch = try await Self.object(
            "{ branch(name: \"\(GitTestHistory.featureBranch)\") { commit { sha } } }", key: "branch", in: repository)

        #expect((branch["commit"] as? [String: Any])?["sha"] as? String == shas[1])
    }

    /// A name that is no local branch gives `null`.
    @Test("branch gives null for a name that is no local branch")
    func branchGivesNullForAnUnknownName() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ branch(name: \"\(Self.unknownRef)\") { name } }", in: repository)

        #expect(reply.codes.isEmpty && reply.isNull("branch"), "errors: \(reply.messages)")
    }

    /// The changes of a branch with a parent are the files since the
    /// merge-base with the parent.
    @Test("the changes of a branch name its parent and its files")
    func theChangesOfABranchNameItsParentAndItsFiles() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.createBranch(named: Self.topicBranch)
        try repository.pointHead(atBranch: Self.topicBranch)
        try repository.write("topic\n", to: Self.secondFile)
        try repository.commit(message: "topic")

        let changes = try await Self.object(
            "{ changes { branch parent { name } files { items { path } } } }", key: "changes", in: repository)
        let files = try #require((changes["files"] as? [String: Any])?["items"] as? [[String: Any]])

        #expect(
            (changes["parent"] as? [String: Any])?["name"] as? String == TemporaryGitRepository.defaultBranch
                && files.map { $0["path"] as? String } == [Self.secondFile])
    }

    /// A range that names no commit gives `INVALID_GIT_REQUEST`.
    @Test("changes with a range that names no commit gives INVALID_GIT_REQUEST")
    func changesWithAnUnknownRangeGivesInvalidGitRequest() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ changes(range: \"\(Self.unknownRef)\") { branch } }", in: repository)

        #expect(reply.codes == [GitGraphError.Code.invalidRequest.rawValue])
    }

    // MARK: - Status

    /// The status of a clean repository is clean, on the current branch.
    @Test("the status of a clean repository is clean")
    func theStatusOfACleanRepositoryIsClean() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let status = try await Self.object(
            "{ status { isClean branch { name } head { sha } } }", key: "status", in: repository)

        #expect(status["isClean"] as? Bool == true && (status["head"] as? [String: Any])?["sha"] as? String == shas[2])
    }

    /// A repository with no commit has no head commit and no branch.
    @Test("a repository with no commit has no head")
    func aRepositoryWithNoCommitHasNoHead() async throws {
        let repository = try TemporaryGitRepository()

        let status = try await Self.object("{ status { head { sha } branch { name } } }", key: "status", in: repository)

        #expect(status["head"] is NSNull && status["branch"] is NSNull)
    }

    /// An untracked file of the work tree is in the status, with its diff
    /// from HEAD.
    @Test("an untracked file is in the status with its diff")
    func anUntrackedFileIsInTheStatusWithItsDiff() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write(Self.untrackedText, to: Self.untrackedFile)

        let status = try await Self.object(
            "{ status { files { items { path isUntracked diff } } } }", key: "status", in: repository)
        let file = try #require(((status["files"] as? [String: Any])?["items"] as? [[String: Any]])?.first)

        #expect(
            file["path"] as? String == Self.untrackedFile && file["isUntracked"] as? Bool == true
                && (file["diff"] as? String)?.contains("+new") == true)
    }

    // MARK: - Blame

    /// `blame` gives one line for each line of the file in the work tree.
    @Test("blame gives each line of the file")
    func blameGivesEachLineOfTheFile() async throws {
        let (repository, shas) = try GitTestHistory.makeThreeCommits()

        let blame = try await Self.object(
            "{ blame(path: \"\(Self.firstFile)\") { path lines { line text state commit { sha } } } }", key: "blame",
            in: repository)
        let lines = try #require(blame["lines"] as? [[String: Any]])

        #expect(
            lines.map { "\($0["text"] ?? ""):\($0["state"] ?? ""):\(($0["commit"] as? [String: Any])?["sha"] ?? "")" }
                == ["3:COMMITTED:\(shas[2])"])
    }

    /// A line that no commit holds points to no commit.
    @Test("an uncommitted line points to no commit")
    func anUncommittedLinePointsToNoCommit() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write("changed\n", to: Self.firstFile)

        let blame = try await Self.object(
            "{ blame(path: \"\(Self.firstFile)\") { lines { state commit { sha } } } }", key: "blame", in: repository)
        let line = try #require((blame["lines"] as? [[String: Any]])?.first)

        #expect(line["state"] as? String == "UNCOMMITTED" && line["commit"] is NSNull)
    }

    /// A path outside the session folder gives `PATH_REFUSED`.
    @Test("blame of a path outside the session folder gives PATH_REFUSED")
    func blameOfAPathOutsideGivesPathRefused() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let reply = try await Self.run("{ blame(path: \"\(Self.outsidePath)\") { path } }", in: repository)

        #expect(reply.codes == [GitGraphError.Code.pathRefused.rawValue])
    }

    // MARK: - Diff

    /// `diff` of two texts gives the semantic diff of the texts.
    @Test("diff of two texts gives the changed entities")
    func diffOfTwoTextsGivesTheChangedEntities() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()

        let diff = try await Self.object(
            #"{ diff(leftText: "{\"a\": 1}", rightText: "{\"a\": 2}", language: "json") { summary { modified } changes { items { entityName changeType } } } }"#,
            key: "diff", in: repository)

        #expect((diff["summary"] as? [String: Any])?["modified"] as? Int == 1)
    }

    /// A cursor of the changes of one diff is no cursor of a diff with other
    /// arguments.
    @Test("a cursor of one diff gives INVALID_CURSOR in another diff")
    func aCursorOfOneDiffGivesInvalidCursorInAnotherDiff() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        let first = try await Self.object(
            #"{ diff(leftText: "{\n\"a\": 1,\n\"b\": 1\n}", rightText: "{\n\"a\": 2,\n\"b\": 2\n}", language: "json") { changes(first: 1) { nextCursor } } }"#,
            key: "diff", in: repository)
        let cursor = try #require((first["changes"] as? [String: Any])?["nextCursor"] as? String)

        let reply = try await Self.run(
            #"{ diff(leftText: "{\n\"a\": 1,\n\"b\": 1\n}", rightText: "{\n\"a\": 3,\n\"b\": 3\n}", language: "json") { changes(after: "\#(cursor)") { nextCursor } } }"#,
            in: repository)

        #expect(reply.codes == [PageError.invalidCursor.code])
    }

    /// `diff` with no argument diffs each uncommitted file against HEAD.
    @Test("diff with no argument diffs the work tree")
    func diffWithNoArgumentDiffsTheWorkTree() async throws {
        let (repository, _) = try GitTestHistory.makeThreeCommits()
        try repository.write(Self.untrackedText, to: Self.untrackedFile)

        let diff = try await Self.object("{ diff { summary { files } } }", key: "diff", in: repository)

        #expect((diff["summary"] as? [String: Any])?["files"] as? Int == 1)
    }

    // MARK: - Errors

    /// A session folder in no repository gives `GIT_FAILED`.
    @Test("a session folder in no repository gives GIT_FAILED")
    func aFolderInNoRepositoryGivesGitFailed() async throws {
        let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName)

        let reply = try await GraphQLReply.run("{ status { isClean } }", on: GitGraph(root: outside))

        #expect(reply.codes == [GitGraphError.Code.gitFailed.rawValue])
    }

    // MARK: - Helpers

    /// Makes an endpoint over a new three-commit history.
    ///
    /// - Returns: The endpoint.
    /// - Throws: When the history cannot be made.
    private static func makeGraph() throws -> GitGraph {
        GitGraph(root: try GitTestHistory.makeThreeCommits().repository.workDirectory)
    }

    /// Runs one document on an endpoint over a repository.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - repository: The repository of the session folder.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws.
    private static func run(_ document: String, in repository: TemporaryGitRepository) async throws -> GraphQLReply {
        try await GraphQLReply.run(document, on: GitGraph(root: repository.workDirectory))
    }

    /// Runs one document that must give no error, and reads one object of
    /// its data.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - key: The response key of the object.
    ///   - repository: The repository of the session folder.
    /// - Returns: The object.
    /// - Throws: When the response has an error or no object at the key.
    private static func object(
        _ document: String, key: String, in repository: TemporaryGitRepository
    ) async throws -> [String: Any] {
        let reply = try await run(document, in: repository)
        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        return try reply.object(key)
    }

    /// The subjects of the commits of a page.
    ///
    /// - Parameter page: The page object.
    /// - Returns: The subjects, in the order of the page.
    private static func subjects(of page: [String: Any]) -> [String] {
        (page["items"] as? [[String: Any]] ?? []).compactMap { $0["subject"] as? String }
    }
}
