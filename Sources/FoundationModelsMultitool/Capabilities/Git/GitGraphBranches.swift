// The branches of the `git` GraphQL endpoint (task `^21ch58j`): the
// `GitBranch` node, which points to its commit and to its parent branch, and
// the `GitChanges` of a branch, by `tools.git.branches` and
// `tools.git.changes`.

import Foundation
import FoundationModelsExtras
import Graphiti

// MARK: - Objects

/// The `GitBranch` object: one local branch.
struct GitGraphBranch: Sendable {
    /// The resolver of the endpoint, for the edges of the branch.
    let resolver: GitGraphResolver

    /// The name of the branch, with no `refs/heads/`.
    let name: String

    /// `true` when HEAD names the branch.
    let isCurrent: Bool

    /// `true` for the main branch of `tools.git.branches`.
    let isMain: Bool

    /// The id of the branch: its name.
    var id: ToolkitID {
        ToolkitID(name)
    }

    /// The start of the full name of a local branch, so that a tag with the
    /// name of the branch does not take its place.
    private static let localBranchPrefix = "refs/heads/"

    /// Resolves `GitBranch.commit`: the commit at the tip of the branch.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The commit, or `nil` for a branch with no commit.
    /// - Throws: The errors of ``GitGraphResolver/commit(at:)``.
    func commit(context _: GitGraphContext, arguments _: NoArguments) throws -> GitGraphCommit? {
        try resolver.commit(at: Self.localBranchPrefix + name)
    }

    /// Resolves `GitBranch.parent`: the branch that this branch merges back
    /// to, by the rule of `tools.git.changes`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The parent, or `nil` when the branch has none.
    /// - Throws: The errors of ``GitGraphResolver/reading(_:)`` and of
    ///   ``GitGraphResolver/branch(named:)``.
    func parent(context _: GitGraphContext, arguments _: NoArguments) async throws -> GitGraphBranch? {
        let parent = try resolver.reading { repository throws(LibGit2Error) in
            try repository.mergeTarget(forBranch: name)
        }
        guard let parent, parent != name else {
            return nil
        }
        return try await resolver.branch(named: parent)
    }

    /// Resolves `GitBranch.changes`: the files that changed on the branch.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The range that takes the place of the parent rule.
    /// - Returns: The changes.
    /// - Throws: The errors of ``GitGraphResolver/changes(branch:range:)``.
    func changes(context _: GitGraphContext, arguments: GitGraphRangeArguments) async throws -> GitGraphChanges {
        try await resolver.changes(branch: name, range: arguments.range)
    }
}

/// The `GitChanges` object: the files that changed on a branch, as
/// `tools.git.changes` gives them.
struct GitGraphChanges: Sendable {
    /// The resolver of the endpoint, for the parent branch.
    let resolver: GitGraphResolver

    /// The result of `tools.git.changes`.
    let result: ChangesResult

    /// Resolves `GitChanges.parent`: the branch that the branch merges back
    /// to.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The parent, or `nil` when the branch has none.
    /// - Throws: The errors of ``GitGraphResolver/branch(named:)``.
    func parent(context _: GitGraphContext, arguments _: NoArguments) async throws -> GitGraphBranch? {
        guard let parent = result.parentBranch else {
            return nil
        }
        return try await resolver.branch(named: parent)
    }

    /// Resolves `GitChanges.files`: one page of the changed files, in path
    /// order.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a bad size or cursor.
    func files(context _: GitGraphContext, arguments: PageArguments) throws -> GitGraphPage<GitGraphChangedFile> {
        try GitGraphPage.cut(
            result.files.map(GitGraphChangedFile.init(path:)), arguments: arguments, id: \.path,
            order: PageOrder { file in .text(file.path) },
            list: GitGraphPageList.of("changes", arguments: [result.branch, result.range]))
    }
}

/// The `GitChangedFile` object: one file that changed on a branch.
struct GitGraphChangedFile: Sendable {
    /// The path of the file, relative to the session folder.
    let path: String

    /// The id of the file: its path.
    var id: ToolkitID {
        ToolkitID(path)
    }
}

// MARK: - Arguments

/// The arguments of `Query.branch`.
struct GitGraphNameArguments: Codable, Sendable {
    /// The name of the branch.
    let name: String
}

/// The arguments of `GitBranch.changes`.
struct GitGraphRangeArguments: Codable, Sendable {
    /// The range: `from..to`, or one ref; `nil` for the parent rule.
    let range: String?
}

/// The arguments of `Query.changes`: the parameters of `tools.git.changes`.
struct GitGraphChangesArguments: Codable, Sendable {
    /// The local branch, or `nil` for the branch that HEAD names.
    let branch: String?

    /// The range: `from..to`, or one ref; `nil` for the parent rule.
    let range: String?
}

// MARK: - Root queries

extension GitGraphResolver {
    /// Resolves `Query.branches`: one page of the local branches, in name
    /// order.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a bad size or cursor; the errors of
    ///   ``allBranches()``.
    func branches(context _: GitGraphContext, arguments: PageArguments) async throws -> GitGraphPage<GitGraphBranch> {
        try GitGraphPage.cut(
            try await allBranches(), arguments: arguments, id: \.name, order: PageOrder { branch in .text(branch.name) },
            list: PageList("branches"))
    }

    /// Resolves `Query.branch`: one local branch.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The name of the branch.
    /// - Returns: The branch, or `nil` when no local branch has the name.
    /// - Throws: The errors of ``allBranches()``.
    func branch(context _: GitGraphContext, arguments: GitGraphNameArguments) async throws -> GitGraphBranch? {
        try await branch(named: arguments.name)
    }

    /// Resolves `Query.changes`: the files that changed on a branch.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The branch and the range.
    /// - Returns: The changes.
    /// - Throws: The errors of ``changes(branch:range:)``.
    func changes(context _: GitGraphContext, arguments: GitGraphChangesArguments) async throws -> GitGraphChanges {
        try await changes(branch: arguments.branch, range: arguments.range)
    }

    /// The local branch with a name.
    ///
    /// - Parameter name: The name of the branch.
    /// - Returns: The branch, or `nil` when no local branch has the name.
    /// - Throws: The errors of ``allBranches()``.
    func branch(named name: String) async throws -> GitGraphBranch? {
        try await allBranches().first { branch in branch.name == name }
    }

    /// The files that changed on a branch, by `tools.git.changes`.
    ///
    /// - Parameters:
    ///   - branch: The local branch, or `nil` for the branch that HEAD names.
    ///   - range: The range, or `nil` for the parent rule.
    /// - Returns: The changes.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` for a session folder in
    ///   no repository; ``GitGraphError/invalidRequest(correction:)`` for a
    ///   correction of the verb, for example an unknown branch or a bad range.
    func changes(branch: String?, range: String?) async throws -> GitGraphChanges {
        _ = try location()
        let verb = Changes(context: git)
        let result = try await Self.unbudgeted {
            try await verb.call(arguments: ChangesArguments(branch: branch, range: range))
        }
        try Self.require(no: result.correction)
        return GitGraphChanges(resolver: self, result: result)
    }

    /// Each local branch, in name order, by `tools.git.branches`.
    ///
    /// - Returns: The branches.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` for a session folder in
    ///   no repository; ``GitGraphError/invalidRequest(correction:)`` for a
    ///   correction of the verb.
    private func allBranches() async throws -> [GitGraphBranch] {
        _ = try location()
        let verb = Branches(context: git)
        let result = try await Self.unbudgeted { try await verb.call(arguments: BranchesArguments()) }
        try Self.require(no: result.correction)
        return result.branches.map { name in
            GitGraphBranch(resolver: self, name: name, isCurrent: name == result.current, isMain: name == result.main)
        }
    }
}

// MARK: - Schema

extension GitGraphAPI {
    /// The name of the `GitBranch` type.
    static let branchTypeName = "GitBranch"

    /// The name of the `GitChangedFile` type.
    static let changedFileTypeName = "GitChangedFile"

    /// The text of the description of a `range` argument.
    private static let rangeDescription =
        "The range: from..to, for example HEAD~1..HEAD, or one ref such as HEAD~3, which reads up to HEAD. None: the "
        + "files since the merge-base with the parent branch; with no parent, the files of the last commit of a clean "
        + "branch, or no committed file of a dirty branch."

    /// The `GitBranch` type.
    ///
    /// - Returns: The type.
    static func branchType() -> SchemaType {
        Type(GitGraphBranch.self, as: branchTypeName) {
            Field("id", at: \.id).description("The id of the branch: its name.")
            Field("name", at: \.name).description("The name of the branch, with no refs/heads/.")
            Field("isCurrent", at: \.isCurrent).description("True when HEAD names this branch.")
            Field("isMain", at: \.isMain).description("True for the main branch: main, else master.")
            Field("commit", at: GitGraphBranch.commit)
                .description("The commit at the tip of the branch, or null for a branch with no commit.")
            Field("parent", at: GitGraphBranch.parent)
                .description("The branch that this branch merges back to, or null when it has none.")
            Field("changes", at: GitGraphBranch.changes) {
                Argument("range", at: \.range).description(rangeDescription)
            }
            .description("The files that changed on the branch, by the rules of Query.changes.")
        }
        .description("One local branch of the repository of the session folder.")
    }

    /// The `GitChanges` type.
    ///
    /// - Returns: The type.
    static func changesType() -> SchemaType {
        Type(GitGraphChanges.self, as: "GitChanges") {
            Field("branch", at: \.result.branch)
                .description("The branch: its name, or HEAD for a detached HEAD, which has no parent.")
            Field("parent", at: GitGraphChanges.parent)
                .description("The branch that the branch merges back to, or null when it has none.")
            Field("range", at: \.result.range)
                .description("The range of the committed files, or null when no range gave them.")
            Field("files", at: GitGraphChanges.files) { return pageArguments(of: PageArguments.self) }
                .description(
                    "Each changed file, relative to the session folder, in path order: the committed files and each "
                        + "uncommitted file (staged, unstaged, renamed or untracked). " + deniedFilesSentence)
        }
        .description("The files that changed on a branch, as tools.git.changes gives them.")
    }

    /// The `GitChangedFile` type.
    ///
    /// - Returns: The type.
    static func changedFileType() -> SchemaType {
        Type(GitGraphChangedFile.self, as: changedFileTypeName) {
            Field("id", at: \.id).description("The id of the file: its path.")
            Field("path", at: \.path).description("The path of the file, relative to the session folder.")
        }
        .description("One file that changed on a branch.")
    }

    /// The `Query.branches` field.
    ///
    /// - Returns: The field.
    static func branchesField() -> SchemaField {
        Field("branches", at: GitGraphResolver.branches) { return pageArguments(of: PageArguments.self) }
            .description("The local branches, in name order.")
    }

    /// The `Query.branch` field.
    ///
    /// - Returns: The field.
    static func branchField() -> SchemaField {
        Field("branch", at: GitGraphResolver.branch) {
            Argument("name", at: \.name).description("The name of the branch, with no refs/heads/.")
        }
        .description("One local branch, or null when no local branch has the name.")
    }

    /// The `Query.changes` field.
    ///
    /// - Returns: The field.
    static func changesField() -> SchemaField {
        Field("changes", at: GitGraphResolver.changes) {
            Argument("branch", at: \.branch)
                .description("The local branch. None: the branch that HEAD names, or HEAD itself when HEAD is detached.")
            Argument("range", at: \.range).description(rangeDescription)
        }
        .description(
            "The files that changed on a branch, as tools.git.changes gives them. An unknown branch, a bad range and "
                + "a repository with no commit give INVALID_GIT_REQUEST.")
    }
}
