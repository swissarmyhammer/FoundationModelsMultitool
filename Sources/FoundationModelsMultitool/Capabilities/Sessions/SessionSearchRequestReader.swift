// The one reader of a session search (D207 (d), (e)): the `search sessions`
// operation of the `sessions` tool and the `searchSessions` field of the
// `sessions` endpoint both turn their arguments into a
// `SessionSearchRequest` here.
//
// The reader parses the query with ``SessionSearchQuery``. Then the
// directory reads the session tokens: `@<session>` goes through the one
// resolver (D199 (d)), and the tag form, `agent:` and `folder:` (and the
// `folder` argument) filter the sessions that the caller can see. The
// searcher of the host gets the result as the session filter of the request.

import Foundation
import FoundationModelsExtras
import ULID

/// What one session search asks for, before the directory reads it.
struct SessionSearchArguments: Sendable {
    /// The text of the query, in the syntax of ``SessionSearchQuery``.
    let text: String

    /// The `folder` argument as written, or `nil`. `.` is the folder of the
    /// caller.
    var folder: String? = nil

    /// True to include the archived sessions (the `archived` argument).
    var includeArchived = false

    /// The most sessions of the page, or `nil` for the default.
    var limit: Int? = nil

    /// The folder of the tab or of the caller session, or `nil` when the
    /// call has none. Its sessions come first (D207 (d)), and a short id or
    /// a slug of `@<session>` looks in it first.
    var callerFolder: URL? = nil

    /// The one session whose hits the search gives, or `nil`.
    var session: ULID? = nil

    /// The cursor of the page, or `nil` for the first page.
    var cursor: String? = nil

    /// The time zone in which a day of `after:` and `before:` starts.
    var timeZone = TimeZone.current
}

/// The session filter of the tokens of a query: each part that is not empty
/// must match.
struct SessionSearchFilter: Sendable {
    /// The sessions that the `@<session>` tokens name.
    let sessions: [ULID]

    /// The tags of the `#<tag>` tokens.
    let tags: [String]

    /// The agent ids of the `agent:` tokens.
    let agents: [String]

    /// The folders of the `folder:` tokens and of the `folder` argument.
    let folders: [URL]

    /// True when the filter keeps each session.
    var keepsEachSession: Bool {
        sessions.isEmpty && tags.isEmpty && agents.isEmpty && folders.isEmpty
    }

    /// Tells if a session passes each part of the filter.
    ///
    /// - Parameter summary: The session.
    /// - Returns: `true` when the session passes.
    func admits(_ summary: SessionSummary) -> Bool {
        let folder = summary.workingDirectory.standardizedFileURL.path
        return sessions.allSatisfy { $0 == summary.id } && tags.allSatisfy(summary.tags.contains)
            && agents.allSatisfy { $0 == summary.agentID }
            && folders.allSatisfy { $0.standardizedFileURL.path == folder }
    }
}

extension SessionsVisibility {
    /// The number of sessions of a search that names no limit (D207 (g)).
    static let defaultSearchLimit = 20

    /// The path of the folder of the caller in a `folder:` token and in the
    /// `folder` argument.
    static let callerFolderPath = "."

    /// The request of one session search, as the viewer sees the sessions.
    ///
    /// - Parameter arguments: What the search asks for.
    /// - Returns: The request for the searcher of the host.
    /// - Throws: ``SessionsRefusal`` for a query with no term or a wrong
    ///   token, for a reference that names no session or more than one
    ///   session, and for a folder that is not absolute; each error of the
    ///   directory.
    func searchRequest(for arguments: SessionSearchArguments) async throws -> SessionSearchRequest {
        let query = try SessionSearchQuery(parsing: arguments.text, timeZone: arguments.timeZone)
        let filter = try await sessionFilter(of: query, arguments: arguments)
        return SessionSearchRequest(
            query: query,
            sessions: filter,
            includeArchived: arguments.includeArchived || query.includesArchived,
            preferredFolder: arguments.callerFolder,
            session: arguments.session,
            limit: Self.limit(arguments.limit, defaultLimit: Self.defaultSearchLimit),
            cursor: arguments.cursor,
            includesExternalSessions: filter == nil && arguments.session == nil)
    }

    /// The limit of one page: `requested` brought into `1...maximumLimit`,
    /// or `defaultLimit` for no limit.
    ///
    /// - Parameters:
    ///   - requested: The limit of the call, or `nil`.
    ///   - defaultLimit: The limit of a call with no limit.
    ///   - maximumLimit: The most items of one page.
    /// - Returns: The limit.
    static func pageLimit(_ requested: Int?, defaultLimit: Int, maximumLimit: Int) -> Int {
        min(limit(requested, defaultLimit: defaultLimit), maximumLimit)
    }

    /// The limit of a call with no largest limit: `requested`, at least 1, or
    /// `defaultLimit` for no limit. A search has no largest limit: the
    /// searcher ranks each session in any case (D207 (c)), and the limit cuts
    /// only the list of the answer.
    ///
    /// - Parameters:
    ///   - requested: The limit of the call, or `nil`.
    ///   - defaultLimit: The limit of a call with no limit.
    /// - Returns: The limit.
    private static func limit(_ requested: Int?, defaultLimit: Int) -> Int {
        max(requested ?? defaultLimit, 1)
    }

    /// The sessions that the tokens of a query keep, among the sessions that
    /// the viewer can see.
    ///
    /// - Parameters:
    ///   - query: The parsed query.
    ///   - arguments: The arguments of the search.
    /// - Returns: The ids, or `nil` when the query and the arguments name no
    ///   session filter.
    /// - Throws: What ``searchRequest(for:)`` throws, but the parse.
    private func sessionFilter(
        of query: SessionSearchQuery, arguments: SessionSearchArguments
    ) async throws -> Set<ULID>? {
        let tokenFolders = try query.folders.map { path throws(SessionsRefusal) in
            try Self.requestFolder(
                path, callerFolder: arguments.callerFolder, outcome: SessionsToolText.searchNotRunSentence,
                parameter: SessionsToolText.folderToken, kind: .invalidQuery)
        }
        let argumentFolder = try arguments.folder.map { path throws(SessionsRefusal) in
            try Self.requestFolder(
                path, callerFolder: arguments.callerFolder, outcome: SessionsToolText.searchNotRunSentence)
        }
        let filter = SessionSearchFilter(
            sessions: try await sessionIDs(referencedBy: query.sessionReferences, lookupFolder: arguments.callerFolder),
            tags: query.tags,
            agents: query.agents,
            folders: tokenFolders + [argumentFolder].compactMap(\.self))
        guard !filter.keepsEachSession else {
            return nil
        }
        return Set(try await eachSession().filter(filter.admits).map(\.id))
    }

    /// The session that each `@<session>` token names, through the one
    /// resolver.
    ///
    /// - Parameters:
    ///   - references: The texts after `@` of the tokens.
    ///   - lookupFolder: The folder in which a short id or a slug looks
    ///     first, or `nil`.
    /// - Returns: The ids, in the order of the tokens.
    /// - Throws: ``SessionsRefusal`` for a reference that names no session or
    ///   more than one session; each error of the directory.
    private func sessionIDs(referencedBy references: [String], lookupFolder: URL?) async throws -> [ULID] {
        var ids: [ULID] = []
        // A loop and not a `map`: each lookup awaits the directory.
        for reference in references {
            ids.append(
                try await sessionID(
                    referencedBy: "@\(reference)", lookupFolder: lookupFolder,
                    outcome: SessionsToolText.searchNotRunSentence))
        }
        return ids
    }

    /// The folder of a `folder:` token or of a `folder` argument: the one
    /// reader of the folder of the search and of the import operations.
    ///
    /// - Parameters:
    ///   - path: The path as written: ``callerFolderPath``, an absolute path,
    ///     or a path that starts with `~`.
    ///   - callerFolder: The folder of the caller, or `nil`.
    ///   - outcome: The sentence of the corrective that tells what the call
    ///     did not do.
    ///   - parameter: The name of the argument or of the token. The default is
    ///     the `folder` argument.
    ///   - kind: The kind of the refusal. The default is `invalidSession`.
    /// - Returns: The folder.
    /// - Throws: ``SessionsRefusal`` for ``callerFolderPath`` in a call with
    ///   no caller folder, and for a relative path.
    static func requestFolder(
        _ path: String, callerFolder: URL?, outcome: String, parameter: String = SessionsToolText.folderParameter,
        kind: SessionsRefusal.Kind = .invalidSession
    ) throws(SessionsRefusal) -> URL {
        guard path.trimmingCharacters(in: .whitespacesAndNewlines) == callerFolderPath else {
            return try SessionsToolInput.absoluteFolder(path, parameter: parameter, kind: kind)
        }
        guard let callerFolder else {
            throw SessionsRefusal(kind, SessionsToolText.noCallerFolder(outcome, parameter: parameter))
        }
        return callerFolder
    }
}
