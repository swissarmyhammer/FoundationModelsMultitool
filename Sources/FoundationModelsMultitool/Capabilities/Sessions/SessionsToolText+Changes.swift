// The text of the change operations of the `sessions` tool: the answers of
// `add session`, `edit session`, `tag session`, `untag session`,
// `remove session` and `fork session`, and their
// correctives (session.md section 8.2, D204, D205).

import FoundationModelsExtras
import ULID

extension SessionsToolText {
    /// The name of the `message` argument of `add session`.
    static let messageParameter = "message"

    /// The name of the `title` argument of `edit session`.
    static let titleParameter = "title"

    /// The sentence of the answer of `add session`.
    static let startSentence = "The session works in the background. Its reply comes to you as a message."

    /// The sentence of the answer of an archive (D204).
    static let archiveSentence = """
        The session is archived. All its work stopped, also its background runs, and it is hidden from the lists. A \
        message to it waits in its inbox, and \(unarchiveCall) brings it back.
        """

    /// The sentence of the answer of an unarchive (D204 (d)).
    static let unarchiveSentence = """
        The session is unarchived: it shows in the lists again. The messages that wait in its inbox can start a turn. \
        The work that the archive stopped does not start again.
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
        The call gives no field to change. Give one or more of \(titleParameter), addTags, removeTags, pinned and archived.
        """

    /// The corrective of an `edit session` call that changes the archive
    /// state of no given session.
    static let noArchiveTarget = """
        The call has archived and no id. Give the id of the session to archive or to unarchive.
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

    /// The call that unarchives a session, which the answer of an archive and
    /// the corrective of a session that is archived already name (D204).
    static var unarchiveCall: String {
        "\(OperationVerbTool.verbName(for: EditSession.opString)) (op `\(EditSession.opString)`) with archived false"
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
    /// - Returns: The answer.
    static func changed(_ summary: SessionSummary, by changes: SessionChanges) -> String {
        [
            changes.title.map { _ in renamed(summary) },
            changes.tags.map { _ in tags(of: summary) },
            changes.pinned.map { _ in pinState(of: summary) },
            changes.archive.map { $0.archived ? archived(summary) : unarchived(summary) },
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

    /// The answer of an archive: the session, its agent and its
    /// folder, then ``archiveSentence``.
    ///
    /// - Parameter summary: The archived session.
    /// - Returns: The answer.
    static func archived(_ summary: SessionSummary) -> String {
        answer("Archived", identity(of: summary), then: archiveSentence)
    }

    /// The corrective of an archive of a session that is archived already.
    ///
    /// - Parameter id: The archived session.
    /// - Returns: The corrective, which names ``unarchiveCall``.
    static func archivedAlready(_ id: ULID) -> String {
        """
        Session \(id.ulidString) is archived already: it is hidden from the lists, and a message to it waits in its \
        inbox. To bring it back, call \(unarchiveCall).
        """
    }

    /// The answer of an unarchive: the session, its agent and its
    /// folder, then ``unarchiveSentence``.
    ///
    /// - Parameter summary: The unarchived session.
    /// - Returns: The answer.
    static func unarchived(_ summary: SessionSummary) -> String {
        answer("Unarchived", identity(of: summary), then: unarchiveSentence)
    }

    /// The corrective of an unarchive of a session that is not
    /// archived (D204 (c)): the call changes nothing.
    ///
    /// - Parameter id: The session.
    /// - Returns: The corrective.
    static func notArchived(_ id: ULID) -> String {
        "Session \(id.ulidString) is not archived: it shows in the lists already. \(notChangedSentence)"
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

    /// The answer of an operation that starts, archives, unarchives or forks a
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
