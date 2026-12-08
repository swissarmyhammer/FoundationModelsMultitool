// The text of the `search sessions` operation of the `sessions` tool: its
// answer (D207 (g)), its correctives, and the correctives of the parse of a
// session search query (D207 (e)).
//
// Each corrective of the parse names the token as the query wrote it, and
// tells the form that the token takes.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension SessionsToolText {
    /// The name of the `query` argument of a session search.
    static let queryParameter = "query"

    /// The example day of the date correctives.
    private static let exampleDay = "2026-11-19"

    /// The corrective of an `after:` or `before:` token whose value is not a
    /// day in the form `YYYY-MM-DD`.
    ///
    /// - Parameter token: The token, as written.
    /// - Returns: The corrective, which names the token and the date form.
    static func wrongSearchDate(_ token: String) -> String {
        singleLine(
            """
            The token \(token) has no valid date. Give the date as YYYY-MM-DD, for example after:\(own: exampleDay) or \
            before:\(own: exampleDay).
            """)
    }

    /// The corrective of a `from:` token whose value names no kind.
    ///
    /// - Parameter token: The token, as written.
    /// - Returns: The corrective, which names the token and each kind.
    static func unknownSearchKind(_ token: String) -> String {
        let forms = SessionSearchQueryParser.fromKinds.map { "from:\($0.rawValue)" }.joined(separator: ", ")
        return singleLine("The token \(token) names no kind of entry. Give one of \(own: forms).")
    }

    /// The corrective of an `is:` token whose value is not `archived`.
    ///
    /// - Parameter token: The token, as written.
    /// - Returns: The corrective, which names the token and `is:archived`.
    static func unknownSearchState(_ token: String) -> String {
        singleLine(
            """
            The token \(token) names no state. Give is:\(own: SessionSearchQueryParser.archivedValue) to include the \
            archived sessions, or remove the token.
            """)
    }

    /// The corrective of a `key:` token with no value.
    ///
    /// - Parameter token: The token, as written.
    /// - Returns: The corrective, which names the token.
    static func searchTokenWithNoValue(_ token: String) -> String {
        singleLine("The token \(token) has no value. Give a value after the colon, or remove the token.")
    }

    /// The corrective of a query that the metadata registry cannot parse.
    ///
    /// - Parameter error: The error of the registry.
    /// - Returns: The corrective, with the problem, the part of the query and
    ///   its place.
    static func wrongQuery(_ error: SearchQueryError) -> String {
        guard error.problem != .empty else {
            return blankText(queryParameter)
        }
        // The range is half-open, and the text names the last character. Each
        // problem but `empty` has a part with one character or more.
        let last = error.position.upperBound - 1
        return singleLine(
            """
            The query is not correct: \(error.localizedDescription) The wrong part is \(error.term), from character \
            \(error.position.lowerBound) to character \(last), where the first character of the query is 0.
            """)
    }

    /// The sentence that gives the query form that excludes a text which is not
    /// the name of a session.
    ///
    /// - Parameter text: The text.
    /// - Returns: The sentence.
    static func excludedText(_ text: String) -> String {
        singleLine("To exclude the text and not a session, write it in quotes: -\(text).")
    }

    /// The line that names the metadata keys of a query that no item has.
    ///
    /// - Parameter keys: The keys.
    /// - Returns: The line, or `nil` for no key.
    private static func unknownKeys(_ keys: [String]) -> String? {
        guard !keys.isEmpty else {
            return nil
        }
        let names = keys.map { "\(word: $0)" as SessionsToolLine }.joined(separator: ", ")
        return singleLine(
            """
            No session has the metadata of these keys of the query: \(names). A term key:value with such a key \
            matches no session, and not:key matches each session. To search for the text, write the term in quotes.
            """)
    }

    // MARK: - search sessions

    /// The name of the UI command that searches the sessions, which each
    /// corrective of a server that cannot search names.
    static let searchUICommand = "Search (⌘F)"

    /// The most hits that the answer gives for one session.
    static let maximumShownHits = 3

    /// The last line of each answer: the limit of the search (D207 (d)).
    static let searchLimitSentence = """
        The search covers the transcripts of the sessions that this server records. For the sessions of other \
        agents such as Claude Code or Codex, it covers only the title, the first and last prompts, the folder and \
        the branch.
        """

    /// The line after the sessions of other agents in an answer.
    static let externalSearchAdvice = """
        To read a session of another agent, use \(ReadExternalSession.opString) with its source and its id.
        """

    /// The sentence of a corrective that tells that the search did not run.
    static let searchNotRunSentence = "The search did not run."

    /// The sentence that tells the user how to search the sessions in the
    /// UI.
    private static let searchInUISentence =
        "The user can search the sessions with the command \(searchUICommand) of the Edit menu."

    /// The corrective of `search sessions` on a server whose host gives no
    /// searcher.
    static let noSearcher = """
        This server cannot search the sessions: its host gives no transcript searcher. \(searchInUISentence)
        """

    /// The name of a `folder:` token of a search query, for a corrective.
    static let folderToken = "\(queryParameter) token folder:"

    /// The corrective of the folder `.` in a call with no caller session.
    ///
    /// - Parameters:
    ///   - outcome: The sentence that tells what the call did not do.
    ///   - parameter: The name of the argument or of the token.
    /// - Returns: The corrective.
    static func noCallerFolder(_ outcome: String, parameter: String) -> String {
        """
        The \(parameter) . is the folder of your session, and this call runs in no session. \(outcome) \
        Give the absolute path of a folder.
        """
    }

    /// The corrective of a searcher that could not search.
    ///
    /// - Parameter error: The error of the searcher.
    /// - Returns: The corrective, which names the UI command.
    static func searchFailed(_ error: any Error) -> String {
        singleLine("The search of the sessions failed: \(error: error). Try the call again. \(own: searchInUISentence)")
    }

    /// The answer of `search sessions`: one line for each session, each with
    /// at most ``maximumShownHits`` hits, then one line for each session of
    /// another agent and ``externalSearchAdvice``, then the keys of the query
    /// that no item has, then ``searchLimitSentence``. With no session of either kind, the line that
    /// no session matches the query, or, when more sessions match, the line
    /// that this page shows none.
    ///
    /// - Parameters:
    ///   - matches: The sessions of the page, in the order of the search.
    ///   - externalSessions: The sessions of other agents that match, the
    ///     best first.
    ///   - unknownKeys: The metadata keys of the query that no item has.
    ///   - query: The query, as written.
    ///   - timeZone: The time zone of the day of each line.
    ///   - moreMatch: True when more sessions match after this page. The
    ///     default is false.
    /// - Returns: The answer.
    static func searchAnswer(
        _ matches: [SessionSearchMatch], externalSessions: [ExternalSessionSummary], unknownKeys: [String],
        query: String, timeZone: TimeZone, moreMatch: Bool = false
    ) -> String {
        let sessionLines = matches.flatMap { searchLines(of: $0, timeZone: timeZone) }
        let externalLines =
            externalSessions.isEmpty
            ? [] : externalSessions.map { externalSessionLine($0) } + [externalSearchAdvice]
        let emptyLine = moreMatch ? noShownSessionOfPage : noSearchMatch(query)
        let lines = sessionLines.isEmpty && externalLines.isEmpty ? [emptyLine] : sessionLines + externalLines
        return (lines + [Self.unknownKeys(unknownKeys), searchLimitSentence].compactMap(\.self)).joined(separator: "\n")
    }

    /// The answer of one page of `search sessions`:
    /// ``searchAnswer(_:externalSessions:unknownKeys:query:timeZone:moreMatch:)``, with the next call before the last
    /// line when more sessions match.
    ///
    /// - Parameters:
    ///   - outcome: The page of the search.
    ///   - arguments: What the search asked for.
    /// - Returns: The answer.
    static func searchPage(_ outcome: SessionSearchOutcome, arguments: SessionSearchArguments) -> SessionsToolPageText {
        let next = outcome.page.nextCursor.map { cursor in
            singleLine(
                """
                More sessions match. To read more, use \(own: SearchSessions.opString) with the same query and \
                cursor \(word: cursor).
                """)
        }
        let answer = searchAnswer(
            outcome.matches, externalSessions: outcome.page.externalSessions.map(\.session),
            unknownKeys: outcome.page.unknownKeys, query: arguments.text, timeZone: arguments.timeZone,
            moreMatch: next != nil)
        guard let next else {
            return SessionsToolPageText(text: answer, next: nil)
        }
        let text = answer.dropLast(searchLimitSentence.count) + next + "\n" + searchLimitSentence
        return SessionsToolPageText(text: String(text), next: next)
    }

    /// The line of a page that shows no session when more sessions match,
    /// for example when each session of the page was deleted after the
    /// searcher indexed it.
    private static let noShownSessionOfPage = "This page shows no session: its sessions are not available now."

    /// The line that no session matches a query.
    ///
    /// - Parameter query: The query, as written.
    /// - Returns: The line.
    private static func noSearchMatch(_ query: String) -> String {
        singleLine("No session matches the query \(query.trimmingCharacters(in: .whitespacesAndNewlines)).")
    }

    /// The lines of one session: `@<short id> <date> – <n> hits (<folder>)
    /// "<name>"`, then one line for each of its first hits.
    ///
    /// The date is the day of the best hit, or the day of the last change of
    /// the session when the best hit has no date.
    ///
    /// - Parameters:
    ///   - match: The session.
    ///   - timeZone: The time zone of the day.
    /// - Returns: The lines.
    private static func searchLines(of match: SessionSearchMatch, timeZone: TimeZone) -> [String] {
        let summary = match.summary
        let date = match.result.hits.first?.date ?? summary.updatedAt
        let day = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().format(date)
        let heading = singleLine(
            """
            @\(word: summary.shortID) \(own: day) – \(match.result.hitCount) hits \
            (\(word: summary.workingDirectory.path)) \(name(of: summary))
            """)
        return [heading] + match.result.hits.prefix(maximumShownHits).map(hitLine)
    }

    /// The line of one hit: `  message <number>, entry <entry id>, "<author>":
    /// "<snippet>"`. The first two values start a read at the hit. A hit with no
    /// message number, with no entry id or of the session item has no such
    /// value. A hit with no author gives the kind of its entry, with no
    /// quotation marks.
    ///
    /// - Parameter hit: The hit.
    /// - Returns: The line.
    private static func hitLine(_ hit: SessionSearchHit) -> String {
        let entry = hit.kind == .session ? nil : hit.entryID
        let facts: [SessionsToolLine?] = [
            hit.messageNumber.map { "message \($0)" },
            entry.map { "entry \(word: $0)" },
            visible(hit.author).map { "\($0)" } ?? "\(word: hit.kind.rawValue)",
        ]
        return singleLine("  \(facts.compactMap(\.self).joined(separator: ", ")): \(hit.snippet)")
    }
}
