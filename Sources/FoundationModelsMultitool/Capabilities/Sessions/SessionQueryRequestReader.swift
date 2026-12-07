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
// - The access rule is the set of the sessions that the viewer can see. It is
//   never a term of the query.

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
    /// **A hidden session.** A term with the id or the name of a session that
    /// the viewer cannot see matches as an id that does not exist, in each
    /// position and also below a "not". The access rule alone is not
    /// sufficient for this: a session that the viewer can see can refer to a
    /// hidden one, so `@<hidden id>` would tell that it exists.
    ///
    /// - A name after `@` looks only at the sessions that the viewer can see.
    ///   So the name of a hidden session gives the same refusal as a name that
    ///   no session has.
    ///   All the names of a query use one read of the directory, so the number of
    ///   the reads tells nothing about a name.
    /// - A full id is not a name, and it gives no refusal. The id of a hidden
    ///   session becomes ``noSessionID`` in each term.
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
        let expression = try await query.expression.mappingTerms { term, isExcluded in
            try await resolved(term, callerFolder: callerFolder, isExcluded: isExcluded, among: candidates)
        }
        return SearchQuery(expression: expression, timeZone: timeZone)
    }

    /// The id that no session has: the first ULID of the year 1970. A term with
    /// the id of a hidden session gets it.
    ///
    /// The id is fixed, so the same text gives the same query on each page.
    static let noSessionID = "00000000000000000000000000"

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
            throw SessionsRefusal(.invalidQuery, SessionsToolText.wrongQuery(error))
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

    /// A term with its full value: a `folder` term, an `@` term and a term with
    /// the id of a hidden session change, and each other term stays as it is.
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
    ) async throws -> SearchQuery.Term {
        switch term.test {
        case .field(key: SearchQuery.Term.folderKey, value: let path):
            let folder = try Self.requestFolder(
                path, callerFolder: callerFolder, outcome: SessionsToolText.searchNotRunSentence,
                parameter: SessionsToolText.folderToken, kind: .invalidQuery)
            return .folder(folder)
        case .field(let key, let value):
            return try await isHidden(value) ? .field(key, Self.noSessionID) : term
        case .reference(let name):
            let id = try sessionID(
                named: name, callerFolder: callerFolder, isExcluded: isExcluded, among: candidates
            ).ulidString
            return .reference(to: try await isHidden(id) ? Self.noSessionID : id)
        case .word, .phrase, .dates, .isTrue, .isNotTrue:
            return term
        }
    }

    /// Whether a value is the id of a session that the viewer cannot see.
    ///
    /// - Parameter value: The value of a term.
    /// - Returns: False for a value that is not an id, for an id that no session
    ///   has, and for a session that the viewer can see.
    /// - Throws: Each error of the directory.
    private func isHidden(_ value: String) async throws -> Bool {
        guard externalViewer != nil, let id = SessionsToolInput.fullSessionID(value),
            try await directory.summary(of: id) != nil
        else {
            return false
        }
        return try await summary(of: id) == nil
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
    ) throws(SessionsRefusal) -> ULID {
        let reference = "@\(name)"
        do {
            return try Self.sessionID(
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
    /// The request of one session search with the query of the registry, as the
    /// viewer sees the sessions.
    ///
    /// - Parameters:
    ///   - arguments: What the search asks for.
    ///   - query: The query of the text of the arguments, from
    ///     ``query(of:callerFolder:timeZone:)``.
    /// - Returns: The request for the searcher of the host.
    /// - Throws: ``SessionsRefusal`` for a folder argument that is not absolute,
    ///   and each error of the directory.
    func queryRequest(for arguments: SessionSearchArguments, query: SearchQuery) async throws -> SessionQueryRequest {
        let expression = query.expression.adding(try Self.addedTerms(of: arguments))
        return SessionQueryRequest(
            query: SearchQuery(expression: expression, timeZone: query.timeZone),
            visible: try await visibleSessionIDs(),
            preferredFolder: arguments.callerFolder,
            session: arguments.session,
            limit: SessionsToolInput.listLimit(arguments.limit) ?? Self.defaultSearchLimit,
            cursor: arguments.cursor,
            includesExternalSessions: arguments.session == nil && expression.canMatchExternalSession)
    }

    /// The terms that the `folder` argument and the `archived` argument add to a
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
        if arguments.includeArchived {
            terms.append(.archivedOrNot)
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

    /// The metadata key that is true for an archived session.
    fileprivate static let archivedKey = "archived"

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
    /// `is:archived || not:archived`: each session. A catalog that hides the
    /// archived sessions by default does not hide them for a query that names
    /// the key.
    fileprivate static let archivedOrNot: Self = {
        let key = SearchQuery.Term.archivedKey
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
        guard case .and(let parts) = self else {
            return .and([self] + terms)
        }
        return .and(parts + terms)
    }
}

// MARK: - The walks with no recursion

/// A client writes the query, so its depth has no limit, and a recursion can end
/// the stack of the process. Each walk of this package over an expression is here,
/// and has a list of its own in the place of the stack.
extension SearchQuery.Expression {
    /// Each term, also an excluded one. The order is not the order of the query.
    fileprivate var terms: [SearchQuery.Term] {
        var terms: [SearchQuery.Term] = []
        var remaining = [self]
        while let expression = remaining.popLast() {
            switch expression {
            case .term(let term): terms.append(term)
            case .and(let parts), .or(let parts): remaining += parts
            case .not(let inner): remaining.append(inner)
            }
        }
        return terms
    }

    /// One step of ``mappingTerms(_:)``.
    private enum MapStep {
        /// Maps an expression, which is below a "not" when `isExcluded` is true.
        case map(SearchQuery.Expression, isExcluded: Bool)

        /// Makes an "and" from this number of mapped parts.
        case and(Int)

        /// Makes an "or" from this number of mapped parts.
        case or(Int)

        /// Makes a "not" from the last mapped part.
        case not
    }

    /// This expression with each term replaced. The form of the expression stays.
    ///
    /// - Parameter transform: Gives the new term. Its second argument is true for
    ///   a term below a "not". The calls are in the order of the query.
    /// - Returns: The expression.
    /// - Throws: The first error of `transform`.
    fileprivate func mappingTerms(
        _ transform: (SearchQuery.Term, _ isExcluded: Bool) async throws -> SearchQuery.Term
    ) async throws -> Self {
        var steps = [MapStep.map(self, isExcluded: false)]
        var mapped: [Self] = []
        while let step = steps.popLast() {
            switch step {
            case .map(.term(let term), let isExcluded):
                mapped.append(.term(try await transform(term, isExcluded)))
            case .map(.and(let parts), let isExcluded):
                steps.append(.and(parts.count))
                steps += parts.reversed().map { .map($0, isExcluded: isExcluded) }
            case .map(.or(let parts), let isExcluded):
                steps.append(.or(parts.count))
                steps += parts.reversed().map { .map($0, isExcluded: isExcluded) }
            case .map(.not(let inner), _):
                steps += [.not, .map(inner, isExcluded: true)]
            case .and(let count):
                mapped.replaceSubrange((mapped.count - count)..., with: [.and(Array(mapped.suffix(count)))])
            case .or(let count):
                mapped.replaceSubrange((mapped.count - count)..., with: [.or(Array(mapped.suffix(count)))])
            case .not:
                mapped.append(.not(mapped.removeLast()))
            }
        }
        return mapped[0]
    }
}
