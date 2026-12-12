// The reader of a session search with the query of the metadata registry
// (``SessionQuerySearcher``, ^3szpszn).
//
// The registry parses the query and applies it: `QUERY.md` of the registry
// defines the syntax, and this package adds no syntax and no filter. Two
// things stay here, because they are not syntax:
//
// - A value that depends on the caller becomes a full value before the search:
//   `folder:.` and `~` become an absolute path, and the short id or the slug
//   of an `@` term becomes the id of the session. The reader changes the terms
//   of the expression, not the text, so it needs no quotes for a path with a
//   space, and it works in a group and below an "or" and a "not".
// - The access rule is a set of sessions apart from the query, never a term
//   of the query. Each caller sees each session, so the set is `nil`.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import ULID

// MARK: - The query of a viewer

extension SessionsVisibility {
    /// The query of a text, with each value that depends on the caller
    /// resolved, as the viewer sees the sessions.
    ///
    /// This is the one reader of a query text about sessions. It needs nothing
    /// of a search, so each other reader of a query text can use it.
    ///
    /// **A hidden session.** The reader does not change the id of a session
    /// that the viewer cannot see. The searcher of the host removes each
    /// reference to such a session before it tests an item
    /// (``SessionQueryRequest/canSeeTarget``), so a term with that id matches as
    /// an id that does not exist. One rule in one place protects each key, each
    /// form of a value and the cursor.
    ///
    /// - A name after `@` looks only at the sessions that the viewer can see.
    ///   So the name of a hidden session gives the same refusal as a name that
    ///   no session has. All the names of a query use one read of the
    ///   directory, so the number of the reads tells nothing about a name.
    /// - A full id is not a name, and it gives no refusal.
    ///
    /// - Parameters:
    ///   - text: The text of the query.
    ///   - callerFolder: The folder of the caller, or `nil`. `folder:.` names
    ///     it, and a short id or a slug looks in it first.
    ///   - timeZone: The time zone in which a day of the query starts.
    /// - Returns: The query.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_QUERY` for a text
    ///   that does not parse and for a folder that is not absolute, with the
    ///   code `NOT_FOUND` for a name that names no session, and with the code
    ///   `AMBIGUOUS_REFERENCE` for a name of more than one session; each error
    ///   of the directory.
    func query(of text: String, callerFolder: URL?, timeZone: TimeZone) async throws -> SearchQuery {
        let query = try Self.parsedQuery(of: text, timeZone: timeZone)
        let candidates = try await nameCandidates(for: query.expression)
        let expression = query.expression
        var terms: [SearchQuery.Term] = []
        for (term, isExcluded) in zip(expression.terms, expression.termsBelowNot) {
            terms.append(
                try await resolved(term, callerFolder: callerFolder, isExcluded: isExcluded, among: candidates))
        }
        return SearchQuery(expression: expression.replacingTerms(with: terms), timeZone: timeZone)
    }

    /// The filter of a search, with each value that depends on the caller
    /// resolved as in the query: the same reader as
    /// ``query(of:callerFolder:timeZone:)``.
    ///
    /// - Parameter arguments: What the search asks for.
    /// - Returns: The filter, or `nil` for a filter that is `nil` or blank,
    ///   which is no filter.
    /// - Throws: What ``query(of:callerFolder:timeZone:)`` throws.
    func filter(of arguments: SessionSearchArguments) async throws -> SearchQuery? {
        guard let text = CatalogListFilter.text(of: arguments.filter) else {
            return nil
        }
        return try await query(of: text, callerFolder: arguments.callerFolder, timeZone: arguments.timeZone)
    }

    /// The query of a text, as the registry parses it.
    ///
    /// - Parameters:
    ///   - text: The text of the query.
    ///   - timeZone: The time zone in which a day of the query starts.
    /// - Returns: The query.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_QUERY`.
    private static func parsedQuery(of text: String, timeZone: TimeZone) throws(SessionsRefusal) -> SearchQuery {
        do {
            return try SearchQuery(parsing: text, timeZone: timeZone)
        } catch {
            throw SessionsRefusal(query: error)
        }
    }

    /// The sessions that the names of an expression can name: each session that
    /// the viewer can see.
    ///
    /// - Parameter expression: The expression.
    /// - Returns: The sessions. None for an expression with no name after `@`,
    ///   which needs no read of the directory.
    /// - Throws: Each error of the directory.
    private func nameCandidates(for expression: SearchQuery.Expression) async throws -> [SessionSummary] {
        let hasName = expression.terms.contains { term in
            guard case .reference(let name) = term.test else {
                return false
            }
            return SessionsToolInput.fullSessionID(name) == nil
        }
        return hasName ? try await eachSession() : []
    }

    /// A term with its full value: a `folder` term and an `@` term change, and
    /// each other term stays as it is.
    ///
    /// - Parameters:
    ///   - term: The term.
    ///   - callerFolder: The folder of the caller, or `nil`.
    ///   - isExcluded: True below a "not".
    ///   - candidates: The sessions that a name can name.
    /// - Returns: The term.
    /// - Throws: What ``query(of:callerFolder:timeZone:)`` throws, but the parse.
    private func resolved(
        _ term: SearchQuery.Term, callerFolder: URL?, isExcluded: Bool, among candidates: [SessionSummary]
    ) async throws(SessionsRefusal) -> SearchQuery.Term {
        switch term.test {
        case .field(key: SearchQuery.Term.folderKey, value: let path):
            let folder = try Self.requestFolder(
                path, callerFolder: callerFolder, outcome: SessionsToolText.searchNotRunSentence,
                parameter: SessionsToolText.folderToken, kind: .invalidQuery)
            return .folder(folder)
        case .reference(let name):
            let id = try await sessionID(
                named: name, callerFolder: callerFolder, isExcluded: isExcluded, among: candidates
            ).ulidString
            return .reference(to: id)
        case .word, .phrase, .field, .dates, .isTrue, .isNotTrue:
            return term
        }
    }

    /// The session that the name of an `@` term names, through the one resolver.
    ///
    /// - Parameters:
    ///   - name: The name, with no `@`.
    ///   - callerFolder: The folder in which a short id or a slug looks first,
    ///     or `nil`.
    ///   - isExcluded: True below a "not": the corrective of a name that names
    ///     no session then also gives the form that excludes the text.
    ///   - candidates: The sessions that a name can name.
    /// - Returns: The id.
    /// - Throws: ``SessionsRefusal`` for a name that names no session or more
    ///   than one session.
    private func sessionID(
        named name: String, callerFolder: URL?, isExcluded: Bool, among candidates: [SessionSummary]
    ) async throws(SessionsRefusal) -> ULID {
        let reference = "@\(name)"
        do {
            return try await Self.sessionID(
                referencedBy: reference, lookupFolder: callerFolder, among: candidates,
                outcome: SessionsToolText.searchNotRunSentence)
        } catch {
            guard isExcluded, error.kind == .notFound else {
                throw error
            }
            throw SessionsRefusal(error.kind, "\(error.message) \(SessionsToolText.excludedText(reference))")
        }
    }
}

// MARK: - The request of a search

extension SessionsVisibility {
    /// The request of one session search with the query of the registry, over
    /// each session.
    ///
    /// - Parameters:
    ///   - arguments: What the search asks for.
    ///   - query: The query of the text of the arguments, from
    ///     ``query(of:callerFolder:timeZone:)``.
    ///   - filter: The filter of the arguments, from ``filter(of:)``, or `nil`.
    /// - Returns: The request for the searcher of the host.
    /// - Throws: ``SessionsRefusal`` for a folder argument that is not absolute,
    ///   and with the code `INVALID_PAGE_SIZE` for a limit under 1.
    func queryRequest(
        for arguments: SessionSearchArguments, query: SearchQuery, filter: SearchQuery?
    ) throws(SessionsRefusal) -> SessionQueryRequest {
        let limit = try SessionsToolInput.pageSize(arguments.limit) ?? SessionsToolInput.defaultPageSize
        let expression = query.expression.adding(try Self.addedTerms(of: arguments))
        let canMatchExternalSession =
            expression.canMatchExternalSession && (filter?.expression.canMatchExternalSession ?? true)
        return SessionQueryRequest(
            query: SearchQuery(expression: expression, timeZone: query.timeZone),
            visible: nil,
            preferredFolder: arguments.callerFolder,
            session: arguments.session,
            limit: limit,
            cursor: arguments.cursor,
            includesExternalSessions: arguments.session == nil && canMatchExternalSession,
            filter: filter)
    }

    /// The terms that the `folder` argument and the `trashed` argument add to a
    /// query.
    ///
    /// - Parameter arguments: What the search asks for.
    /// - Returns: The terms: none for a call with neither argument.
    /// - Throws: ``SessionsRefusal`` for a folder that is not absolute.
    private static func addedTerms(
        of arguments: SessionSearchArguments
    ) throws(SessionsRefusal) -> [SearchQuery.Expression] {
        var terms: [SearchQuery.Expression] = []
        if let path = arguments.folder {
            let folder = try requestFolder(
                path, callerFolder: arguments.callerFolder, outcome: SessionsToolText.searchNotRunSentence)
            terms.append(.term(.folder(folder)))
        }
        if arguments.includeTrashed {
            terms.append(.trashedOrNot)
        }
        return terms
    }
}

extension SearchQuery {
    /// Whether a term of the query names a metadata key.
    ///
    /// - Parameter key: The key, in lower case.
    /// - Returns: False for a key that the query does not have.
    func names(key: String) -> Bool {
        expression.terms.contains { $0.key == key }
    }
}

extension SearchQuery.Term {
    /// The metadata key that the term tests, or `nil` for a word, a phrase and a
    /// cross reference.
    fileprivate var key: String? {
        switch test {
        case .word, .phrase, .reference: nil
        case .field(let key, _), .dates(let key, _), .isTrue(let key), .isNotTrue(let key): key
        }
    }

    /// The metadata key of the folder of a session.
    fileprivate static let folderKey = "folder"

    /// The metadata key of the agent of a session.
    private static let agentKey = "agent"

    /// The keys of the facts that only a session of this server has.
    private static let ownSessionKeys: Set = [SearchMetadata.Key.tags, agentKey, folderKey]

    /// Whether the term can match a session of another agent
    /// (``SessionQueryRequest/includesExternalSessions``).
    ///
    /// The switch has no default, so a new kind of term of the registry does
    /// not compile before it has a decision here.
    fileprivate var canMatchExternalSession: Bool {
        switch test {
        case .word, .phrase: true
        case .reference: false
        case .field(let key, _), .dates(let key, _), .isTrue(let key), .isNotTrue(let key):
            !Self.ownSessionKeys.contains(key)
        }
    }

    /// The term that keeps the items with a value.
    ///
    /// - Parameters:
    ///   - key: The metadata key.
    ///   - value: The value.
    /// - Returns: The term.
    fileprivate static func field(_ key: String, _ value: String) -> Self {
        Self(text: "\(key):\(value)", test: .field(key: key, value: value))
    }

    /// The term that keeps the sessions of a folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The term, with the standardized path.
    fileprivate static func folder(_ folder: URL) -> Self {
        .field(folderKey, folder.standardizedFileURL.path)
    }

    /// The term that keeps the items that refer to a session.
    ///
    /// - Parameter id: The id of the session.
    /// - Returns: The term.
    fileprivate static func reference(to id: String) -> Self {
        Self(text: "@\(id)", test: .reference(id))
    }
}

extension SearchQuery.Expression {
    /// `is:trashed || not:trashed`: each session. The registry hides the
    /// sessions in the Trash by default, but not for a query that names the key
    /// `trashed`.
    fileprivate static let trashedOrNot: Self = {
        let key = SearchMetadata.Key.trashed
        return .or([
            .term(SearchQuery.Term(text: "is:\(key)", test: .isTrue(key: key))),
            .term(SearchQuery.Term(text: "not:\(key)", test: .isNotTrue(key: key))),
        ])
    }()

    /// Whether each term can match a session of another agent.
    fileprivate var canMatchExternalSession: Bool {
        terms.allSatisfy(\.canMatchExternalSession)
    }

    /// This expression and each of `terms`, in one "and".
    ///
    /// The terms go into the top "and" of this expression when it has one. A
    /// plain word directly in the top "and" ranks the sessions, and in an "and"
    /// below it the same word is a test of the text. So an "and" around the
    /// query would change what the query gives.
    ///
    /// - Parameter terms: The terms to add.
    /// - Returns: The expression. This expression when `terms` is empty.
    fileprivate func adding(_ terms: [Self]) -> Self {
        guard !terms.isEmpty else {
            return self
        }
        return .and(conjuncts + terms)
    }
}
