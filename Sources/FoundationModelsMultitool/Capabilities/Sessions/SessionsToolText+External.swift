// The text of the `list external sessions`, `count external sessions`,
// `read external session`,
// `continue external session` and `rebuild external session index`
// operations of the `sessions` tool: their answers and their correctives
// (D212, design section 5.8).
//
// Only the user can give access to the sessions of a source, with the
// command Allow Access to <source> Sessions… of the File menu. Thus each
// corrective of a source with no access tells the agent to ask the user.

import Foundation
import FoundationModelsExtras

extension SessionsToolText {
    /// What to do after a host failed at a call that is safe to send again.
    private static let externalRetrySentence =
        "If the error names an argument, correct it. If it names none, try the call again."

    /// The name of the `source` argument of the external session operations.
    static let externalSourceParameter = "source"

    /// The name of the `id` argument of the external session operations.
    static let externalIDParameter = "id"

    /// The sentence of a corrective that tells that `list external sessions`
    /// did not list.
    static let externalNotListedSentence = "Nothing was listed."

    /// The sentence of a corrective that tells that
    /// `count external sessions` did not count.
    static let externalNotCountedSentence = "Nothing was counted."

    /// The sentence of a corrective that tells that
    /// `continue external session` made no session.
    static let externalNotContinuedSentence = "No session was made."

    /// The sentence of a corrective that tells that the
    /// `externalSessionChanges` subscription follows no folder.
    static let externalNotFollowedSentence = "No change is followed."

    /// The text of an external session with no title and no prompt.
    private static let noExternalTextText: SessionsToolLine = "(no text)"

    /// The text of an external session with no working folder.
    private static let noExternalFolderText: SessionsToolLine = "(no folder)"

    /// The display name of each source that the corrective of Allow Access
    /// names, by the source id.
    private static let sourceNames = ["claude-code": "Claude Code", "codex": "Codex"]

    /// The label of each kind of entry that the text of a read shows, by the
    /// kind (D209 (c)). An entry of another kind shows its kind.
    private static let entryLabels = [
        SessionsToolContext.userMessageKind: "user",
        "agent_message_chunk": "agent",
        "tool_call": "tool",
        "tool_call_update": "tool result",
        "plan": planLabel,
        "plan_update": planLabel,
    ]

    /// The label of an entry that gives a plan.
    private static let planLabel = "plan"

    /// What the mark of a cut tells for a turn of `read external session`
    /// that does not fit alone.
    ///
    /// - Parameter file: The file of the session that the answer names, or
    ///   `nil` when the answer names no file.
    /// - Returns: The text.
    static func restOfExternalTurn(file: URL?) -> String {
        restOfExternalItem("turn", file: file)
    }

    /// What the mark of a cut tells for a message of `read external session`
    /// that does not fit alone.
    ///
    /// - Parameter file: The file of the session that the answer names, or
    ///   `nil` when the answer names no file.
    /// - Returns: The text.
    static func restOfExternalMessage(file: URL?) -> String {
        restOfExternalItem("message", file: file)
    }

    /// What the mark of a cut tells for an item of `read external session`
    /// that does not fit alone. It sends the model to the file of the session
    /// only when the answer names that file.
    ///
    /// - Parameters:
    ///   - item: The name of the item: `turn` or `message`.
    ///   - file: The file of the session that the answer names, or `nil`.
    /// - Returns: The text.
    private static func restOfExternalItem(_ item: String, file: URL?) -> String {
        guard file != nil else {
            return """
                \(SessionsToolPageText.restOfItem) The answer names no file of this session, so the rest of this \
                \(item) cannot be read now.
                """
        }
        return """
            \(SessionsToolPageText.restOfItem) The full \(item) is in the file of the session that the answer names, \
            and the file tools can read it in parts.
            """
    }

    /// The `limit` guide of `read external session`.
    static let externalReadLimit = """
        Optional. With offset or entry, the most messages to give. \(SessionsToolText.sizeBelowOne) With none of the two, \
        another name of turns. The default is \(SessionsToolInput.defaultPageSize). When the items do not all fit in \
        your context, the read gives the first ones that fit, and the next call for the rest.
        """

    /// The corrective of an external session operation on a server whose
    /// host gives no external session host.
    static let noExternalSessionHost = """
        This server cannot read the sessions of other agents: its host gives no external session host. The user \
        can see the sessions of other agents in the sidebar of the app.
        """

    /// The last line of each answer of `list external sessions`.
    static let externalListAdvice = """
        To read a session, use \(ReadExternalSession.opString) with its source and its id. To continue it in a new \
        session of this server, use \(ContinueExternalSession.opString). Each continue makes a new session.
        """

    /// The line of `list external sessions` when no session matches.
    static let noExternalSession = "No session of another agent matches."

    /// The command of the UI that gives access to the sessions of a source.
    ///
    /// - Parameter source: The source agent.
    /// - Returns: The title of the command.
    static func allowAccessCommand(_ source: String) -> SessionsToolLine {
        let name: SessionsToolLine = sourceNames[source].map { "\(own: $0)" } ?? "\(word: source)"
        return "Allow Access to \(name) Sessions…"
    }

    /// The corrective of a cursor that is not a cursor of a read of a
    /// transcript.
    ///
    /// - Parameter cursor: The cursor of the request.
    /// - Returns: The text.
    static func transcriptInvalidCursor(_ cursor: String) -> String {
        singleLine(
            """
            The cursor \(word: cursor) is not a cursor of this read, or the transcript was written again after the \
            answer that gave it. Do not give this cursor again: start the read again with no cursor.
            """)
    }

    /// The corrective of a cursor that is not a cursor of a page of the
    /// list, for the sessions, the external sessions and the results of a
    /// search.
    ///
    /// - Parameter cursor: The cursor of the request.
    /// - Returns: The text.
    static func externalInvalidCursor(_ cursor: String) -> String {
        singleLine(
            """
            The cursor \(word: cursor) is not a cursor of a page of this list. Use the next cursor of the last page, \
            or no cursor.
            """)
    }

    /// The corrective of a call for a source whose sessions the host cannot
    /// read: the host does not know the source, or it has no access.
    ///
    /// - Parameter source: The source agent.
    /// - Returns: The text, which tells the agent to check the source, and then
    ///   to ask the user.
    static func unreadableExternalSource(_ source: String) -> String {
        let cause: SessionsToolLine = "This server does not know the source \(word: source), or it has no access to it."
        return singleLine("\(cause) Check the source first. \(own: noExternalSourceAccess(source))")
    }

    /// The line of `list external sessions` for a source with no access.
    ///
    /// - Parameter source: The source agent.
    /// - Returns: The text, which tells the agent to ask the user.
    static func noExternalSourceAccess(_ source: String) -> String {
        singleLine(
            """
            No access to the sessions of \(word: source). Ask the user to run \(allowAccessCommand(source)) of the \
            File menu. An agent cannot give access to a folder.
            """)
    }

    /// The corrective of an external session that the index does not have.
    ///
    /// - Parameter session: The external session.
    /// - Returns: The corrective.
    static func unknownExternalSession(_ session: ExternalSessionID) -> String {
        singleLine(
            """
            The index has no session \(word: session.sourceID) of \(word: session.source). Use \
            \(own: ListExternalSessions.opString) to find the source and the id of a session.
            """)
    }

    /// The corrective of a folder of a new session that does not exist or
    /// that the host cannot write.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The corrective, which names the `folder` argument.
    static func externalFolderUnavailable(_ folder: URL) -> String {
        singleLine(
            """
            The folder \(word: folder.path) does not exist, or this app has no access to it. \
            \(own: externalNotContinuedSentence) Give the absolute path of a folder that exists and that the user \
            opened in the app in the `folder` argument, or ask the user to open the folder.
            """)
    }

    /// The corrective of a host that could not list the external sessions.
    ///
    /// - Parameter error: The error of the host.
    /// - Returns: The corrective.
    static func externalListFailed(_ error: any Error) -> String {
        singleLine("The list of the sessions of other agents failed: \(error: error). \(own: externalRetrySentence)")
    }

    /// The corrective of a host that could not read an external session.
    ///
    /// - Parameters:
    ///   - session: The external session.
    ///   - error: The error of the host.
    /// - Returns: The corrective.
    static func externalReadFailed(_ session: ExternalSessionID, _ error: any Error) -> String {
        singleLine(
            """
            The read of the session \(word: session.sourceID) of \(word: session.source) failed: \(error: error). \
            \(own: externalRetrySentence)
            """)
    }

    /// The corrective of a host that could not continue an external session.
    ///
    /// - Parameters:
    ///   - request: The request of the continue.
    ///   - error: The error of the host.
    /// - Returns: The corrective.
    static func externalContinueFailed(_ request: ExternalSessionContinueRequest, _ error: any Error) -> String {
        singleLine(
            """
            The continue of the session \(word: request.session.sourceID) of \(word: request.session.source) failed: \
            \(error: error). Use \(own: ListExternalSessions.opString) to check the source and the id, and to see \
            if the new session exists, before you try the call again.
            """)
    }

    /// The corrective of a host that could not count the external sessions.
    ///
    /// - Parameter error: The error of the host.
    /// - Returns: The corrective.
    static func externalCountFailed(_ error: any Error) -> String {
        singleLine("The count of the sessions of other agents failed: \(error: error). \(own: externalRetrySentence)")
    }

    /// The answer of `count external sessions`: the line of the counts,
    /// `Sessions in the index of <source> in <folder>: <n> typed, <n>
    /// automated.`, and
    /// the line of the index state when the index is not complete for the
    /// scope of the count.
    ///
    /// - Parameter outcome: The counts of the host and their scope.
    /// - Returns: The answer.
    static func externalSessionCounts(_ outcome: ExternalSessionCountOutcome) -> String {
        let counts = outcome.counts
        let source: SessionsToolLine = outcome.source.map { " of \(word: $0)" } ?? ""
        let folder: SessionsToolLine = outcome.folder.map { " in \(word: $0.path)" } ?? ""
        let countLine = singleLine(
            """
            Sessions in the index\(source)\(folder): \(counts.typedCount) typed, \(counts.automatedCount) automated.
            """)
        let indexLines = counts.indexState.isComplete ? [] : [incompleteIndexLine(counts.indexState)]
        return ([countLine] + indexLines).joined(separator: "\n")
    }

    /// The corrective of a host that could not rebuild the index of a
    /// source.
    ///
    /// - Parameters:
    ///   - source: The source agent.
    ///   - error: The error of the host.
    /// - Returns: The corrective.
    static func externalRebuildFailed(_ source: String, _ error: any Error) -> String {
        singleLine(
            """
            The rebuild of the index of the sessions of \(word: source) failed: \(error: error). \
            \(own: externalRetrySentence)
            """)
    }

    /// The answer of `rebuild external session index`.
    ///
    /// - Parameter source: The source agent.
    /// - Returns: The answer, which tells that the read continues after the
    ///   call.
    static func startedExternalIndexRebuild(_ source: String) -> String {
        singleLine(
            """
            The rebuild of the index of the sessions of \(word: source) started. The index removed the sessions of \
            \(word: source), and now finds and reads each file of \(word: source) again. Until the read ends, \
            \(own: ListExternalSessions.opString) gives fewer sessions of \(word: source). To see the progress, use \
            \(own: CountExternalSessions.opString).
            """)
    }

    /// The line of the index state when the index is not complete.
    ///
    /// - Parameter state: The index state.
    /// - Returns: The line.
    static func incompleteIndexLine(_ state: ExternalSessionIndexState) -> String {
        """
        The index is not complete: it read \(state.filesRead) of \(state.filesFound) session files. A later call \
        can give more sessions.
        """
    }

    /// The answer of `list external sessions`: one line for each session, the
    /// next call when more sessions match, one line for each source with no access, one line of the index state
    /// when the index is not complete, and ``externalListAdvice``.
    ///
    /// - Parameter page: The page of the host.
    /// - Returns: The answer.
    static func externalSessionList(_ page: ExternalSessionPage) -> SessionsToolPageText {
        let sessionLines = page.sessions.isEmpty ? [noExternalSession] : page.sessions.map(externalSessionLine)
        let next = page.nextCursor.map { moreSessions(op: ListExternalSessions.opString, cursor: $0) }
        let moreLines = [next].compactMap(\.self)
        let accessLines = page.unreadableSources.map(noExternalSourceAccess)
        // A list of one folder gives the progress of that folder, else the progress of each root.
        let state = page.folderIndexState ?? page.indexState
        let indexLines = state.isComplete ? [] : [incompleteIndexLine(state)]
        let lines = sessionLines + moreLines + accessLines + indexLines + [externalListAdvice]
        return SessionsToolPageText(text: lines.joined(separator: "\n"), next: next)
    }

    /// The line of one external session: `<source> <id> <date> – <facts>
    /// (<folder>) "<text>"`. The facts are `automated`, the state of the index
    /// when the index has not read the file, `continued <date> as <id>` for each
    /// session that a continue made from it, and the branch.
    ///
    /// - Parameter session: The external session.
    /// - Returns: The line.
    static func externalSessionLine(_ session: ExternalSessionSummary) -> String {
        let text: SessionsToolLine = session.displayText.map { "\($0)" } ?? noExternalTextText
        let folder: SessionsToolLine = session.cwd.map { "(\(word: $0.path))" } ?? noExternalFolderText
        let continued = session.continuedSessions.map { continued in
            "continued \(continued.createdAt) as \(continued.sessionID)" as SessionsToolLine
        }
        let details: [SessionsToolLine?] =
            [session.isAutomated ? "automated" : nil, session.state == .read ? nil : "\(word: session.state.rawValue)"]
            + continued + [session.gitBranch.map { "branch \(word: $0)" }]
        let facts = details.compactMap(\.self)
        let tail: SessionsToolLine = facts.isEmpty ? "" : " – \(facts.joined(separator: ", "))"
        return singleLine(
            "\(word: session.source) \(word: session.sourceID) \(session.displayDate)\(tail) \(folder) \(text)")
    }

    /// The lines of the facts of the index in the answer of
    /// `read external session`: the absolute path of the file when the index
    /// gives it, and one line for each session that a continue made from the
    /// session.
    ///
    /// - Parameter summary: The entry of the session in the index, or `nil`.
    /// - Returns: The lines, or none.
    static func externalSessionFactLines(_ summary: ExternalSessionSummary?) -> [String] {
        let fileLines = (summary?.fileURL).map { [singleLine("The file of the session is \(word: $0.path).")] } ?? []
        return fileLines
            + (summary?.continuedSessions ?? []).map {
                "Continued \($0.createdAt.formatted(.iso8601)) as the session \($0.sessionID.ulidString)."
            }
    }

    /// The answer of `read external session`: a header line, the facts of
    /// the index, the text of each turn of the range, and the next turn to
    /// read.
    ///
    /// - Parameter reading: The turns of the range.
    /// - Returns: The answer.
    static func externalSessionText(_ reading: ExternalSessionReading) -> SessionsToolPageText {
        let name = sessionName(reading.session)
        let facts = externalSessionFactLines(reading.summary)
        let factTexts = facts.isEmpty ? [] : [facts.joined(separator: "\n")]
        guard let first = reading.turns.first, let last = reading.turns.last else {
            let count = reading.lastTurnOfSession ?? 0
            let header =
                count > 0
                ? singleLine("\(name) has \(count) turns. Give a fromTurn from 1 to \(count).")
                : singleLine("\(name) has no turns.")
            return SessionsToolPageText(text: ([header] + factTexts).joined(separator: "\n\n"), next: nil)
        }
        let header = singleLine("\(name): turns \(first.number) to \(last.number).")
        let turnTexts = reading.turns.map { turn in
            (["Turn \(turn.number)"] + turn.lines).joined(separator: "\n")
        }
        let next = reading.nextTurn.map { (_: Int) -> String in
            let scope = TranscriptCursor.scope(ofExternal: reading.session)
            let cursor = TranscriptCursor.after(last, in: reading, scope: scope).text
            return "More turns follow. To read more, use \(ReadExternalSession.opString) with cursor \(cursor)."
        }
        let tail = next ?? "This is the last turn of the session."
        return SessionsToolPageText(
            text: ([header] + factTexts + turnTexts + [tail]).joined(separator: "\n\n"), next: next)
    }

    /// The line of one entry of an external session in the text of a read,
    /// or `nil` for an entry that the text does not show: a thought.
    ///
    /// The line is `<label>: "<text>"`, or `<label> (<status>): "<text>"` when
    /// the entry has a status. A kind with no label is in quotation marks, so
    /// that it cannot look like one. The text is the `title` of the payload, then
    /// each `text` value. For a plan, the text is its items (``planItems(in:)``),
    /// all on one line. Values at `text` that have more than one line keep
    /// their lines in a fence after the line.
    ///
    /// - Parameter entry: The entry.
    /// - Returns: The line, or `nil`.
    static func externalEntryLine(_ entry: SessionTranscriptEntry) -> String? {
        guard entry.kind != SessionsToolContext.thoughtKind else {
            return nil
        }
        let label: SessionsToolLine = entryLabels[entry.kind].map { "\(own: $0)" } ?? "\(entry.kind)"
        let heading: SessionsToolLine = "\(label)\(status(of: entry.payload))"
        let title = topLevelText("title", in: entry.payload).map { "\($0)" as SessionsToolLine }
        guard entryLabels[entry.kind] != planLabel else {
            let items = planItems(in: entry.payload).joined(separator: "; ")
            return singleLine("\(heading): \([title, items].compactMap(\.self).joined(separator: ": "))")
        }
        let text = textValues(in: entry.payload).joined(separator: " ")
        guard !hasLineBreak(text) else {
            return singleLine("\([heading, title].compactMap(\.self).joined(separator: ": ")):") + "\n" + fenced(text)
        }
        let body = [title, text.isEmpty ? nil : "\(text)"].compactMap(\.self).joined(separator: ": ")
        return singleLine("\(heading): \(body)")
    }

    /// The text of a key at the top of a payload.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - payload: The payload of an entry.
    /// - Returns: The text, or `nil` when the payload has no text at the key.
    private static func topLevelText(_ key: String, in payload: OperationValue) -> String? {
        guard case .object(let fields) = payload, case .string(let text)? = fields[key] else {
            return nil
        }
        return text
    }

    /// Each text at a `text` key of a value, at each depth, in the order of
    /// ``orderedFields(_:)``.
    ///
    /// - Parameter value: The value.
    /// - Returns: The texts.
    private static func textValues(in value: OperationValue) -> [String] {
        guard case .object(let fields) = value else {
            return []
        }
        return orderedFields(fields).flatMap { key, value -> [String] in
            if key == "text", case .string(let text) = value {
                return [text]
            }
            return textValues(in: value)
        }
    }

    /// The fields of an object in the order of a reader. An
    /// `OperationValue` has a list as an object whose keys are the positions.
    ///
    /// - Parameter fields: The fields.
    /// - Returns: The fields with a whole number as the key, in the order of the
    ///   numbers, and then the other fields in the order of the text of their
    ///   keys. Two keys with the same number are in the order of their text.
    private static func orderedFields(
        _ fields: [String: OperationValue]
    ) -> [(key: String, value: OperationValue)] {
        fields.sorted { left, right in
            let (leftNumber, rightNumber) = (Int(left.key) ?? .max, Int(right.key) ?? .max)
            return leftNumber == rightNumber ? left.key < right.key : leftNumber < rightNumber
        }
    }

    /// The `status` field of an object, in brackets.
    ///
    /// - Parameter value: The object.
    /// - Returns: The status with a space before it, or no text for none.
    private static func status(of value: OperationValue) -> SessionsToolLine {
        topLevelText("status", in: value).map { " (\(word: $0))" } ?? ""
    }

    /// Each item of a plan, `"<content>" (<status>)`, in the order of
    /// ``orderedFields(_:)``.
    ///
    /// The host gives the list of the items as an object with the index of each
    /// item as its key. An item is an object with a text at the key `content`.
    ///
    /// - Parameter value: The payload of a plan, or a part of it.
    /// - Returns: The items.
    private static func planItems(in value: OperationValue) -> [SessionsToolLine] {
        guard case .object(let fields) = value else {
            return []
        }
        if let content = topLevelText("content", in: value) {
            return ["\(content)\(status(of: value))"]
        }
        return orderedFields(fields).flatMap { planItems(in: $0.value) }
    }

    /// The answer of `continue external session`.
    ///
    /// - Parameter outcome: The new session, as the host gives it.
    /// - Returns: The answer, with the short id, the name, the id and the
    ///   folder of the new session.
    static func continuedExternalSession(_ outcome: ExternalSessionContinueOutcome) -> String {
        let summary = outcome.summary
        let session = outcome.request.session
        return singleLine(
            """
            Continued the session \(word: session.sourceID) of \(word: session.source) as the new session \
            @\(word: summary.shortID) (id \(summary.id)) in \(word: summary.workingDirectory.path) with the name \
            \(name(of: summary)). The source did not change.
            """)
    }
}
