// The text of the change operations of the `sessions` tool: the answers of
// `add session`, `edit session`, `tag session`, `untag session`,
// `trash session`, `restore session`, `empty trash` and `fork session`, and
// their correctives (session.md section 8.2, D204, D205).

import FoundationModelsExtras
import ULID

extension SessionsToolText {
    /// The name of the `message` argument of `add session`.
    static let messageParameter = "message"

    /// The name of the `title` argument of `edit session`.
    static let titleParameter = "title"

    /// The sentence of the answer of `add session`.
    static let startSentence = "The session works in the background. Its reply comes to you as a message."

    /// The sentence of the answer of a trash (D204).
    static let trashSentence = """
        The session is in the Trash. All its work stopped, also its background runs, and it is hidden from the \
        lists. A message to it waits in its inbox. \(restoreCall) puts it back, and \(emptyTrashCall) deletes it for \
        good.
        """

    /// The sentence of the answer of a restore (D204 (d)).
    static let restoreSentence = """
        The session is out of the Trash: it shows in the lists again. The messages that wait in its inbox can start \
        a turn. The work that the trash stopped does not start again.
        """

    /// The sentence of the answer of `fork session` (D205): the fork works
    /// alone, and a message to it uses `send message`.
    static let forkSentence = """
        The fork has the history up to the cut and then works alone: it does not report back to you. To send it \
        a message, use `\(SendMessage.opString)`.
        """

    /// The sentence of the corrective of a session operation whose `id` names
    /// more than one session.
    static let notChangedSentence = "Nothing changed."

    /// The corrective of an `edit session` call with no field to change.
    static let nothingToChange = """
        The call gives no field to change. Give one or more of \(titleParameter), addTags, removeTags, pinned and \(reasoningEffortParameter).
        """

    /// The corrective of `empty trash` with an empty list of `ids`: it names
    /// no session, and only a call with no `ids` deletes each session in the
    /// Trash.
    static let noTrashIDs = """
        The ids list is empty, so it names no session. Give the sessions in the Trash to delete, or give no ids to \
        delete each session in the Trash. \(notChangedSentence)
        """

    /// The corrective of a call of an operation that is now a field of
    /// `edit session`. The call changes nothing.
    ///
    /// - Parameters:
    ///   - name: The op string that the operation had.
    ///   - field: The field of `edit session` and its value.
    /// - Returns: The corrective.
    static func retiredOp(_ name: String, field: String) -> String {
        """
        The sessions tool has no operation `\(name)` now. Call `\(EditSession.opString)` with the id and \(field). \
        \(notChangedSentence)
        """
    }

    /// The corrective of a call of `read inbox`, an operation that the tool had
    /// before. The messages to the caller are the field `messages` of the
    /// group `sessions`, and the mark is `edit message`. The call reads and
    /// marks nothing.
    static let retiredReadInbox = """
        The sessions tool has no operation `read inbox` now. Read the messages to your session with the field \
        `messages` of the group `sessions` of the `graphql` tool, with the filter `not:read` for the messages that \
        you did not read, and `first` and `after` for the pages. Mark messages read with `edit message` (the \
        mutation `updateMessage`), and give `upTo` true to mark each unread message before the message too. \
        No message was read or marked.
        """

    /// The corrective of a `list sessions` call with a filter field that the
    /// operation had: each field is a term of the query text in `filter` now.
    ///
    /// - Parameter fields: Each old field of the call, as the call writes its
    ///   name, with the query form that takes its place.
    /// - Returns: The corrective.
    static func retiredListFilters(_ fields: [(name: String, queryForm: String)]) -> String {
        let forms = fields.map { field in "For \(field.name), use \(field.queryForm)." }.joined(separator: " ")
        return """
            `\(ListSessions.opString)` takes one filter now: the query text in `filter`. \(forms) \
            No session was listed.
            """
    }

    /// The corrective of an edit with a tag in `addTags` and in `removeTags`.
    ///
    /// - Parameter tags: The tags in the two lists.
    /// - Returns: The corrective.
    static func tagsInBothLists(_ tags: Set<String>) -> String {
        let count = tags.count
        return "\(count) \(count == 1 ? "tag is" : "tags are") in addTags and in removeTags. Give each tag in one list. "
            + notChangedSentence
    }

    /// The corrective of a `tag session` or `untag session` call with no tag.
    static let noTags = "Give at least one tag in \(tagsParameter). \(tagRule)"

    /// The corrective of a tag that only looks like a tag of the session: the same text in other characters.
    ///
    /// - Parameter tag: The tag of the call.
    /// - Returns: The corrective.
    static func lookalikeTag(_ tag: String) -> String {
        "The tag \"\(tag)\" looks like a tag of the session, but it has other characters. Give the tag as the session "
            + "has it. " + notChangedSentence
    }

    /// The call that restores a session, which the answer of a trash and the
    /// corrective of a session in the Trash name (D204).
    static var restoreCall: String {
        "\(codeModeVerb(of: RestoreSession.self)) (op `\(RestoreSession.opString)`)"
    }

    /// The call that deletes the sessions in the Trash for good, which the
    /// answer of a trash names.
    static var emptyTrashCall: String {
        "\(codeModeVerb(of: EmptyTrash.self)) (op `\(EmptyTrash.opString)`)"
    }

    /// The answer of `add session`: the new session, its agent and its
    /// folder, then ``startSentence``.
    ///
    /// - Parameter summary: The new session.
    /// - Returns: The answer.
    static func started(_ summary: SessionSummary) -> String {
        answer("Started", identity(of: summary), then: startSentence)
    }

    /// The answer of `edit session` and of each operation that does a part of
    /// its work: the text of each change, one on each line.
    ///
    /// - Parameters:
    ///   - summary: The session after the call.
    ///   - changes: The changes of the call.
    ///   - reasoningEffort: The reasoning effort that the host stored, or `nil` when the call did not set it.
    /// - Returns: The answer.
    static func changed(
        _ summary: SessionSummary, by changes: SessionChanges, reasoningEffort: String? = nil
    ) -> String {
        [
            changes.title.map { _ in renamed(summary) },
            changes.tags.map { _ in tags(of: summary) },
            changes.pinned.map { _ in pinState(of: summary) },
            reasoningEffort.map { reasoningEffortSet(of: summary.id, stored: $0) },
            changes.trash.map { $0.trashed ? trashed(summary) : restored(summary) },
        ]
        .compactMap(\.self)
        .joined(separator: "\n")
    }

    /// The answer of `tag session` and `untag session`: the tags that the
    /// session has after the call.
    ///
    /// - Parameter summary: The session after the call.
    /// - Returns: The answer.
    static func tags(of summary: SessionSummary) -> String {
        guard !summary.tags.isEmpty else {
            return "Session \(summary.id.ulidString) has no tags."
        }
        return singleLine("Session \(summary.id) has the tags: \(tagList(of: summary)).")
    }

    /// The answer of a change of the title: the new title of the session.
    ///
    /// - Parameter summary: The session after the call, which has a title.
    /// - Returns: The answer.
    static func renamed(_ summary: SessionSummary) -> String {
        singleLine("Session \(summary.id) has the title \(summary.title ?? "" as String).")
    }

    /// The answer of a change of the pin: the pin state of
    /// the session after the call.
    ///
    /// - Parameter summary: The session after the call.
    /// - Returns: The answer.
    static func pinState(of summary: SessionSummary) -> String {
        summary.isPinned
            ? "Session \(summary.id.ulidString) is pinned. It shows in the Pinned list of this server."
            : "Session \(summary.id.ulidString) is not pinned."
    }

    /// The answer of a trash: the session, its agent and its folder, then
    /// ``trashSentence``.
    ///
    /// - Parameter summary: The session in the Trash.
    /// - Returns: The answer.
    static func trashed(_ summary: SessionSummary) -> String {
        answer("Trashed", identity(of: summary), then: trashSentence)
    }

    /// The corrective of a trash of a session that is in the Trash already.
    ///
    /// - Parameter id: The session in the Trash.
    /// - Returns: The corrective, which names ``restoreCall``.
    static func trashedAlready(_ id: ULID) -> String {
        """
        Session \(id.ulidString) is in the Trash already: it is hidden from the lists, and a message to it waits in \
        its inbox. To put it back, call \(restoreCall).
        """
    }

    /// The answer of a restore: the session, its agent and its folder, then
    /// ``restoreSentence``.
    ///
    /// - Parameter summary: The restored session.
    /// - Returns: The answer.
    static func restored(_ summary: SessionSummary) -> String {
        answer("Restored", identity(of: summary), then: restoreSentence)
    }

    /// The corrective of a restore of a session that is not in the Trash
    /// (D204 (c)): the call changes nothing.
    ///
    /// - Parameter id: The session.
    /// - Returns: The corrective.
    static func notInTrash(_ id: ULID) -> String {
        "Session \(id.ulidString) is not in the Trash: it shows in the lists already. \(notChangedSentence)"
    }

    /// The answer of `empty trash`: the count of the deleted sessions and
    /// the id of each one.
    ///
    /// - Parameter ids: The deleted sessions, their subagent sessions too.
    /// - Returns: The answer.
    static func emptied(_ ids: [ULID]) -> String {
        guard !ids.isEmpty else {
            return "The Trash has no session to delete. \(notChangedSentence)"
        }
        let count = ids.count
        return "Deleted \(count) \(count == 1 ? "session" : "sessions") for good: "
            + ids.map(\.ulidString).joined(separator: ", ") + "."
    }

    /// The answer of `fork session`: the id, the short id and the name of the
    /// fork, then ``forkSentence``.
    ///
    /// - Parameter fork: The fork.
    /// - Returns: The answer.
    static func forked(_ fork: SessionSummary) -> String {
        answer(
            "Forked", "\(fork.id): short id \(word: fork.shortID), name @\(word: fork.slug)", then: forkSentence)
    }

    /// The corrective of a text argument that holds only space.
    ///
    /// - Parameter parameter: The name of the argument.
    /// - Returns: The corrective.
    static func blankText(_ parameter: String) -> String {
        "The \(parameter) is empty. Give a \(parameter) with text."
    }

    /// The answer of an operation that starts, trashes, restores or forks a
    /// session: the verb, the session, then a sentence.
    ///
    /// - Parameters:
    ///   - verb: What the operation did, as the first word of the answer.
    ///   - session: The id of the session and what the answer tells about it.
    ///   - sentence: What follows from the change.
    /// - Returns: The answer.
    private static func answer(_ verb: String, _ session: SessionsToolLine, then sentence: String) -> String {
        singleLine("\(own: verb) session \(session). \(own: sentence)")
    }

    /// The id, the agent and the folder of a session.
    ///
    /// - Parameter summary: The session.
    /// - Returns: The text.
    private static func identity(of summary: SessionSummary) -> SessionsToolLine {
        "\(summary.id): agent \(agent(of: summary)), folder \(word: summary.workingDirectory.path)"
    }
}
