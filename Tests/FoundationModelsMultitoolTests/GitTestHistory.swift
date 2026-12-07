// `GitTestHistory` — the repository histories that the git test suites share.
//
// The suites of the `LibGit2` layer and the suites of the verbs read the same
// histories. One builder for each history keeps the two kinds of suite on the
// same facts, thus a change to a history changes both kinds at one time.

import Foundation

@testable import MultitoolTestSupport

/// The repository histories that the git test suites share.
///
/// A namespace, not a value: each builder makes a new temporary repository,
/// thus each test holds its own repository and the tests run in parallel
/// safely.
enum GitTestHistory {

    /// The branch that each history makes at an older commit. HEAD does not
    /// move to it.
    static let featureBranch = "feature"

    /// The folder that the last commit of
    /// ``makeRemovedFolder(firstText:secondText:)`` removes from the work
    /// folder, relative to the work folder.
    static let removedFolder = "old"

    /// The file of ``makeRemovedFolder(firstText:secondText:)``, relative to
    /// the work folder. It is two folders below ``removedFolder``.
    static let removedFolderFile = "\(removedFolder)/dir/a.txt"

    /// The folder that ``makeRemovedFolder(firstText:secondText:)`` keeps in
    /// the work folder. A test can use it as a root in a subfolder.
    static let keptFolder = "src"

    /// Makes a repository with three commits on the branch of HEAD:
    ///
    /// 1. `first` writes `a.txt`.
    /// 2. `second` writes `src/b.txt`. ``featureBranch`` stops here.
    /// 3. `third` changes `a.txt`.
    ///
    /// - Returns: The repository, and the sha of each commit, oldest first.
    /// - Throws: When a write, a commit, or the branch fails.
    static func makeThreeCommits() throws -> (repository: TemporaryGitRepository, shas: [String]) {
        let repository = try TemporaryGitRepository()
        try repository.write("1\n", to: "a.txt")
        let first = try repository.commit(message: "first")
        try repository.write("b\n", to: "src/b.txt")
        let second = try repository.commit(message: "second")
        try repository.createBranch(named: featureBranch)
        try repository.write("3\n", to: "a.txt")
        let third = try repository.commit(message: "third")
        return (repository, [first, second, third])
    }

    /// The branch of ``makeMergeHistory()`` that the merge brings in.
    static let sideBranch = "side"

    /// Makes a repository with a merge on the branch of HEAD:
    ///
    /// 1. `base` writes `a.txt`. ``sideBranch`` starts here.
    /// 2. `main 1` and `main 2` change `a.txt` on the branch of HEAD.
    /// 3. `side 1` and `side 2` write `side.txt` on ``sideBranch``. They do
    ///    not change `a.txt`.
    /// 4. `merge` merges ``sideBranch`` into the branch of HEAD. It keeps
    ///    `a.txt` of `main 2`.
    ///
    /// A page of the log that ends on one branch has the commits of the
    /// other branch after it. Thus a walk that starts again at the last
    /// commit of a page loses those commits.
    ///
    /// - Returns: The repository, and the sha of each commit in the order of
    ///   the steps.
    /// - Throws: When a write, a commit, a branch, or the merge fails.
    static func makeMergeHistory() throws -> (repository: TemporaryGitRepository, shas: [String]) {
        let repository = try TemporaryGitRepository()
        try repository.write("base\n", to: "a.txt")
        let base = try repository.commit(message: "base")
        try repository.createBranch(named: sideBranch)
        try repository.write("main 1\n", to: "a.txt")
        let main1 = try repository.commit(message: "main 1")
        try repository.write("main 2\n", to: "a.txt")
        let main2 = try repository.commit(message: "main 2")
        try repository.pointHead(atBranch: sideBranch)
        try repository.write("base\n", to: "a.txt")
        try repository.write("side 1\n", to: "side.txt")
        let side1 = try repository.commit(message: "side 1")
        try repository.write("side 2\n", to: "side.txt")
        let side2 = try repository.commit(message: "side 2")
        try repository.pointHead(atBranch: TemporaryGitRepository.defaultBranch)
        try repository.write("main 2\n", to: "a.txt")
        let merge = try repository.commitMerge(ofBranch: sideBranch, message: "merge")
        return (repository, [base, main1, main2, side1, side2, merge])
    }

    /// Makes a repository with two versions of one file: the commit `first`
    /// writes `firstText`, ``featureBranch`` stops there, and the commit
    /// `second` writes `secondText`.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the work folder.
    ///   - firstText: The text of the first commit.
    ///   - secondText: The text of the second commit.
    /// - Returns: The repository.
    /// - Throws: When a write, a commit, or the branch fails.
    static func makeTwoVersions(
        of path: String,
        firstText: String,
        secondText: String
    ) throws -> TemporaryGitRepository {
        let repository = try TemporaryGitRepository()
        try repository.write(firstText, to: path)
        try repository.commit(message: "first")
        try repository.createBranch(named: featureBranch)
        try repository.write(secondText, to: path)
        try repository.commit(message: "second")
        return repository
    }

    /// Makes a repository with three commits on the branch of HEAD:
    ///
    /// 1. `first` writes ``removedFolderFile`` with `firstText`, and
    ///    `keep.txt` in ``keptFolder``.
    /// 2. `second` writes ``removedFolderFile`` with `secondText`.
    /// 3. `third` removes ``removedFolder`` from the work folder.
    ///
    /// - Parameters:
    ///   - firstText: The text of the first commit.
    ///   - secondText: The text of the second commit.
    /// - Returns: The repository, and the sha of each commit, oldest first.
    /// - Throws: When a write, a removal, or a commit fails.
    static func makeRemovedFolder(
        firstText: String,
        secondText: String
    ) throws -> (repository: TemporaryGitRepository, shas: [String]) {
        let repository = try TemporaryGitRepository()
        try repository.write(firstText, to: removedFolderFile)
        try repository.write("keep\n", to: "\(keptFolder)/keep.txt")
        let first = try repository.commit(message: "first")
        try repository.write(secondText, to: removedFolderFile)
        let second = try repository.commit(message: "second")
        try FileManager.default.removeItem(
            at: repository.workDirectory.appendingPathComponent(removedFolder, isDirectory: true))
        let third = try repository.commit(message: "third")
        return (repository, [first, second, third])
    }
}
