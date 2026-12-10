// The GraphQL schema of the `git` endpoint (task `^21ch58j`): the context,
// the root resolver and its shared steps, and the Graphiti API.
//
// The nodes of the graph are in their own files: the commits in
// `GitGraphCommits.swift`, the branches and the changes in
// `GitGraphBranches.swift`, the status, the blame and the diff in
// `GitGraphWorkTree.swift`, and the pages in `GitGraphPage.swift`.
//
// The endpoint does the work of the git verbs: each resolver calls the verb
// that does its work (`tools.git.log`, `commit`, `blame`, `changes`, `diff`,
// `branches`), or the `LibGit2` layer that the verbs call, over the same
// `GitContext`. A verb gives a recoverable failure in band, as a
// `correction`; the endpoint gives it as `INVALID_GIT_REQUEST`.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - Context

/// The context of one call of the `git` endpoint.
struct GitGraphContext: GraphQLRunContext {
    /// The warnings of the call.
    let warnings = ResponseWarnings()
}

// MARK: - Resolver

/// The root resolver of the `git` endpoint over the context of a session
/// folder.
///
/// Each node of the graph holds the resolver, thus a field of a node reads
/// the same repository as the root field that gave the node.
struct GitGraphResolver: Sendable {
    /// The context that the git verbs share: the session folder, its path
    /// guard and its repository.
    let git: GitContext

    /// The text of a libgit2 failure, before the code of libgit2. The text
    /// of libgit2 itself can have an absolute path, and a client must not see
    /// where a folder is on the disk.
    private static let libGit2FailureText = "libgit2 cannot read the repository"

    /// The repository of the session folder.
    ///
    /// - Returns: The location of the repository.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` for a session folder in
    ///   no repository, in a bare repository, or in a repository that libgit2
    ///   cannot open.
    func location() throws -> GitRepositoryLocation {
        switch git.repository {
        case .success(let location):
            return location
        case .failure(let rejection):
            throw GitGraphError.gitFailed(reason: rejection.correctiveMessage)
        }
    }

    /// Opens the repository of the session folder, and runs one read through
    /// the `LibGit2` layer.
    ///
    /// - Parameter read: The read.
    /// - Returns: The value of the read.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` for a session folder in
    ///   no repository and for a read that libgit2 cannot make;
    ///   `CancellationError` when the task of the call is cancelled.
    func reading<Value>(_ read: (_ repository: LibGit2Repository) throws(LibGit2Error) -> Value) throws -> Value {
        let location = try location()
        do {
            return try read(try LibGit2Repository(discoveringFrom: location.workDirectory))
        } catch where error.isCancelled {
            throw CancellationError()
        } catch {
            throw GitGraphError.gitFailed(reason: "\(Self.libGit2FailureText) (libgit2 code \(error.code)).")
        }
    }

    /// The commit that a ref names.
    ///
    /// - Parameter ref: A branch, a tag, a sha, or a form such as `HEAD~1`.
    /// - Returns: The commit, or `nil` when the ref names no commit.
    /// - Throws: The errors of ``reading(_:)``.
    func commit(at ref: String) throws -> GitGraphCommit? {
        let facts = try reading { repository throws(LibGit2Error) -> LibGit2Commit? in
            guard let id = try repository.commitID(forRevision: ref) else {
                return nil
            }
            return try repository.commitFacts(withID: id)
        }
        return facts.map { facts in GitGraphCommit(resolver: self, facts: facts) }
    }

    /// Sends a path argument through the path guard of the session.
    ///
    /// The folders of the path can be absent, because the path can name a
    /// file of the history.
    ///
    /// - Parameters:
    ///   - path: The path of the call.
    ///   - kinds: The kinds of refusal that throw. A refusal of another kind
    ///     stays with the verb, which gives it as its correction
    ///     (`INVALID_GIT_REQUEST`).
    /// - Throws: ``GitGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and ``GitGraphError/pathDenied(reason:)`` for a
    ///   denied path, each when `kinds` holds its kind.
    func checkPath(_ path: String, refusing kinds: Set<PathViolation.Kind> = [.refused, .denied]) throws {
        if case .failure(let violation) = git.pathGuard.validatePath(path, absentFolders: .accepted),
            kinds.contains(violation.kind)
        {
            throw GitGraphError.refusing(violation)
        }
    }

    /// Sends a path argument through the path guard, and gives its location.
    ///
    /// - Parameter path: The path of the call.
    /// - Returns: The URL that the guard gives.
    /// - Throws: ``GitGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and ``GitGraphError/pathDenied(reason:)`` for a
    ///   denied path.
    func guardedURL(of path: String) throws -> URL {
        switch git.pathGuard.validatePath(path, absentFolders: .accepted) {
        case .success(let url):
            return url
        case .failure(let violation):
            throw GitGraphError.refusing(violation)
        }
    }

    /// Gives the correction of a verb as an error.
    ///
    /// - Parameter correction: The correction of the verb, or `nil`.
    /// - Throws: ``GitGraphError/invalidRequest(correction:)`` for a
    ///   correction.
    static func require(no correction: String?) throws {
        if let correction {
            throw GitGraphError.invalidRequest(correction: correction)
        }
    }

    /// Runs a verb with no text budget of a model.
    ///
    /// A verb that a host mounts directly cuts its result to the budget of
    /// the model of the call (`ToolContext.modelTextBudget`). A client of the
    /// endpoint reads the whole value, and the page size is its cut, thus the
    /// verb runs here with no tool context.
    ///
    /// - Parameter call: The call of the verb.
    /// - Returns: The result of the verb.
    /// - Throws: The error of the verb.
    static func unbudgeted<Value: Sendable>(_ call: @Sendable () async throws -> Value) async throws -> Value {
        try await ToolContext.$current.withValue(nil) {
            try await call()
        }
    }
}

// MARK: - The API

/// The Graphiti engine of the `git` endpoint.
struct GitGraphAPI: API {
    /// One type of the schema.
    typealias SchemaType = TypeComponent<GitGraphResolver, GitGraphContext>

    /// One root field of the schema.
    typealias SchemaField = FieldComponent<GitGraphResolver, GitGraphContext>

    /// The schema of the endpoint, built once. It does not depend on a
    /// session folder: the resolver that a call gives holds the git context.
    static let builtSchema = Result { try makeSchema() }

    /// The text of the description of a `path` argument.
    static let pathDescription =
        "The path of a file, relative to the session folder. A path outside the session folder gives PATH_REFUSED, "
        + "and a path that the host denies gives PATH_DENIED."

    /// The sentence that a list or a diff adds to its description: it leaves
    /// out each file in a denied path of the host.
    static let deniedFilesSentence = "A file in a path that the host denies is not in it."

    /// The text of the description of a `ref` argument.
    static let refDescription = "A branch, a tag, a sha, or a form such as HEAD~1."

    /// The root resolver.
    let resolver: GitGraphResolver

    /// The schema.
    let schema: Schema<GitGraphResolver, GitGraphContext>

    /// Builds the schema of the endpoint.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<GitGraphResolver, GitGraphContext> {
        try SchemaBuilder(GitGraphResolver.self, GitGraphContext.self)
            .addToolkitScalars()
            .addToolkitIDScalar()
            .add {
                fileStatusEnum()
                commitType()
                commitFileType()
                pageType(of: GitGraphCommit.self, itemType: commitTypeName, description: "One page of commits.")
                pageType(
                    of: GitGraphCommitFile.self, itemType: commitFileTypeName,
                    description: "One page of the files that a commit changed.")
                branchType()
                pageType(of: GitGraphBranch.self, itemType: branchTypeName, description: "One page of local branches.")
                changesType()
                changedFileType()
                pageType(
                    of: GitGraphChangedFile.self, itemType: changedFileTypeName,
                    description: "One page of the files that changed on a branch.")
                statusType()
                statusFileType()
                pageType(
                    of: GitGraphStatusFile.self, itemType: statusFileTypeName,
                    description: "One page of the uncommitted files of the working tree.")
                blameStateEnum()
                blameType()
                blameLineType()
                diffSummaryType()
                entityChangeType()
                pageType(
                    of: GitGraphEntityChange.self, itemType: entityChangeTypeName,
                    description: "One page of the changes of a semantic diff.")
                diffType()
            }
            .addQuery {
                statusField()
                branchesField()
                branchField()
                commitField()
                commitsField()
                changesField()
                blameField()
                diffField()
            }
            .build()
    }

    /// The arguments `first` and `after` of a field that gives a page.
    ///
    /// A field writes them with `return`, because the argument builder of
    /// Graphiti takes no list.
    ///
    /// - Parameter arguments: The arguments type of the field.
    /// - Returns: The two arguments.
    static func pageArguments<Arguments: GitGraphPaged>(
        of arguments: Arguments.Type
    ) -> [ArgumentComponent<Arguments>] {
        [
            Argument(GraphQLPage.firstArgument, at: \Arguments.first).defaultValue(ListPaging.defaultSize)
                .description(ListPaging.firstText),
            Argument(GraphQLPage.afterArgument, at: \Arguments.after).description(ListPaging.afterText),
        ]
    }
}

/// The arguments of a field that gives a page: `first` and `after`.
protocol GitGraphPaged: Decodable, Sendable {
    /// The most items of the page, or `nil` for the default.
    var first: Int? { get }

    /// The cursor of the page before, or `nil` for the first page.
    var after: String? { get }
}

extension PageArguments: GitGraphPaged {}
