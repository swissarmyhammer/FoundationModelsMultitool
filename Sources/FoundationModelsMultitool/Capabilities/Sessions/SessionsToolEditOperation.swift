// `edit session` of the `sessions` tool, and the one code path of each change
// of the facts of a session (TestudoApp D250).
//
// `edit session` changes the title, the tags, the pin and the reasoning effort. `tag session` and
// `untag session` each do a part of its work. Each one, `trash session`,
// `restore session`, and the mutation of each one, makes a ``SessionChanges``
// and gives it to ``SessionsToolContext/change(session:with:)``. Thus each one
// gives the same result as the equal `edit session` call, and refuses a call
// with the same corrective.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// Changes the title, the tags, the pin and the reasoning effort of a session (`edit session`).
/// The verbs `rename`, `update` and `change` are its aliases.
@Generable
@Operation(
    verb: "edit", noun: "session",
    description: """
        Change the given fields of a session; the other fields stay. To move a session to the Trash, use \
        `trash session`.
        """, exposure: .graphQL)
struct EditSession {
    /// The session to change: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// The new title.
    @Guide(description: SessionsToolText.optionalTitle)
    var title: String?

    /// The tags to add.
    @Guide(description: "Optional. The tags to add. The other tags stay. \(SessionsToolText.tagRule)")
    var addTags: [String]?

    /// The tags to remove.
    @Guide(
        description: """
            Optional. The tags to remove. The other tags stay. A tag in addTags and in removeTags is refused.
            """)
    var removeTags: [String]?

    /// Whether the session is in the Pinned list.
    @Guide(description: "Optional. True to pin the session, false to unpin it.")
    var pinned: Bool?

    /// The new reasoning effort of the session.
    @Guide(
        description: """
            Optional. The new reasoning effort of the session. The host checks the value and stores it, and the \
            answer gives the value that the host stored.
            """)
    var reasoningEffort: String?
}

extension EditSession {
    /// Changes each given field of the session `id`, or of the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One text for each change, as the operation of only that
    ///   change gives it, or a corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { _ in
            SessionChanges(
                title: title, tags: SessionChanges.Tags(add: addTags, remove: removeTags), pinned: pinned,
                reasoningEffort: reasoningEffort)
        }
    }
}

/// The changes of the facts of one session, as the call gives them. A field
/// that is `nil` does not change.
struct SessionChanges: Sendable {
    /// A change of the tags of a session: the tags to add and the tags to
    /// remove. A tag in the two lists is refused, because the call does not
    /// say what it wants.
    struct Tags: Sendable {
        /// The tags to add, or `nil` for none. A given list must name a tag.
        let add: [String]?

        /// The tags to remove, or `nil` for none. A given list must name a tag.
        let remove: [String]?

        /// Makes a change of the tags, or `nil` when the two lists are `nil`.
        ///
        /// - Parameters:
        ///   - add: The tags to add, or `nil`.
        ///   - remove: The tags to remove, or `nil`.
        init?(add: [String]?, remove: [String]?) {
            guard add != nil || remove != nil else {
                return nil
            }
            self.add = add
            self.remove = remove
        }

        /// The tags to add to a session and the tags to remove from it.
        ///
        /// A text that is equal to a tag of the session is that tag, also when
        /// the tag is outside the tag rule. So each tag that a session has can
        /// stay and can go away.
        ///
        /// - Parameter current: The tags that the session has.
        /// - Returns: The tags to add and the tags to remove.
        /// - Throws: ``SessionsRefusal`` for a given list that names no tag,
        ///   and for a tag in the two lists.
        func difference(from current: Set<String>) throws(SessionsRefusal) -> (added: Set<String>, removed: Set<String>)
        {
            let both = Set(add ?? []).intersection(remove ?? [])
            guard both.isEmpty else {
                throw SessionsRefusal(.invalidSession, SessionsToolText.tagsInBothLists(both))
            }
            let added = try add.map { texts throws(SessionsRefusal) in
                try SessionsToolInput.tags(texts, of: current).subtracting(current)
            }
            let removed = try remove.map { texts throws(SessionsRefusal) in
                try SessionsToolInput.tags(texts, of: current)
            }
            return (added ?? [], removed ?? [])
        }
    }

    /// A move of a session to the Trash, or out of it.
    struct Trash: Sendable {
        /// True to move the session to the Trash, false to restore it.
        let trashed: Bool

        /// The session or the user that makes the change.
        let actor: SessionMessageSender
    }

    /// The new title, with any space around it.
    var title: String?

    /// The change of the tags.
    var tags: Tags?

    /// True to pin the session, false to unpin it.
    var pinned: Bool?

    /// The new reasoning effort, which the host of the effort checks and stores, or `nil` for no change.
    var reasoningEffort: String?

    /// The move to the Trash or out of it.
    var trash: Trash?

    /// The sessions that a short id and a slug look at: the sessions in the
    /// Trash for a restore (D204 (c)), and the other sessions for each other
    /// change.
    var scope: SessionsReferenceScope {
        trash?.trashed == false ? .inTrash : .outsideTrash
    }
}

/// A session after a call of ``SessionsToolContext/change(session:with:)``, and the value that the host stored when
/// the call set the reasoning effort.
struct ChangedSession: Sendable {
    /// The session after the call.
    let summary: SessionSummary

    /// The reasoning effort that the host stored, or `nil` when the call did not set it. The host can normalize
    /// the value of the call, so this is the value that the answer gives.
    let reasoningEffort: String?
}

extension SessionsToolContext {
    /// Makes each change of `changes` on a session, for `edit session`, for
    /// each operation that does a part of its work, and for their mutations.
    ///
    /// It reads each value before the first write. The add of the tags is the
    /// first write, and the directory refuses a tag outside the tag rule there.
    /// The removal of a tag has no rule. Thus a value that is not valid changes
    /// nothing. The set of the reasoning effort comes before the writes of the directory, because only the host
    /// can check its value: a host that refuses the value changes nothing. The move to the Trash or out of it is
    /// the last change, because a trash stops the turn of the session.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - changes: The changes.
    /// - Returns: The session after the call, and the reasoning effort that the host stored.
    /// - Throws: ``SessionsRefusal`` for a call with no change, a blank title,
    ///   a tag change with no tag, the trash of a session in the Trash, the
    ///   restore of a session that is not in the Trash, a reasoning effort
    ///   with no host of it (`REASONING_EFFORT_UNAVAILABLE`) and a host that
    ///   refuses the effort (`REASONING_EFFORT_FAILED`);
    ///   `SessionDirectoryError.unknownSession` when no session has the id;
    ///   and each other error of the directory.
    func change(session target: ULID, with changes: SessionChanges) async throws -> ChangedSession {
        var summary = try await existingSummary(of: target)
        let title = try changes.title.map { text in
            try SessionsToolInput.requiredText(text, parameter: SessionsToolText.titleParameter)
        }
        let tags = try changes.tags?.difference(from: summary.tags)
        if let trash = changes.trash {
            try Self.requireChange(of: summary, by: trash)
        }
        guard
            title != nil || tags != nil || changes.pinned != nil || changes.reasoningEffort != nil
                || changes.trash != nil
        else {
            throw SessionsRefusal(.invalidSession, SessionsToolText.nothingToChange)
        }

        // The host checks the effort, so the set comes before each write of the directory.
        var stored: String?
        if let effort = changes.reasoningEffort {
            let host = try Self.requiredReasoningEffortHost(reasoningEffortHost)
            stored = try await Self.setReasoningEffort(effort, of: target, with: host)
        }

        // The add is the first write, and it refuses a tag outside the rule. So
        // an edit with such a tag changes nothing.
        if let tags, !tags.added.isEmpty {
            summary = try await directory.addTags(tags.added, to: target)
        }
        if let tags, !tags.removed.isEmpty {
            summary = try await directory.removeTags(tags.removed, from: target)
        }
        if let title {
            summary = try await directory.setTitle(title, of: target)
        }
        if let pinned = changes.pinned {
            summary = try await directory.setPinned(pinned, of: target)
        }
        if let trash = changes.trash {
            summary =
                trash.trashed
                ? try await directory.trash(target, by: trash.actor)
                : try await directory.putBack(target, by: trash.actor)
        }
        return ChangedSession(summary: summary, reasoningEffort: stored)
    }

    /// Checks that a move to the Trash or out of it changes the session.
    ///
    /// - Parameters:
    ///   - summary: The session before the change.
    ///   - trash: The change.
    /// - Throws: ``SessionsRefusal`` for the trash of a session in the Trash
    ///   and for the restore of a session that is not in the Trash
    ///   (D204 (c)).
    private static func requireChange(
        of summary: SessionSummary, by trash: SessionChanges.Trash
    ) throws(SessionsRefusal) {
        guard (summary.state == .trashed) == trash.trashed else {
            return
        }
        throw trash.trashed
            ? SessionsRefusal(.trashedSession, SessionsToolText.trashedAlready(summary.id))
            : SessionsRefusal(.notInTrash, SessionsToolText.notInTrash(summary.id))
    }

    /// Changes the session `id`, or the caller session, for the caller session,
    /// and answers the text of each change. The person gets a notice of the
    /// change (D78 (c)), with the kind of ``SessionChanges/noticeKind``.
    ///
    /// - Parameters:
    ///   - id: The session reference, or `nil` for the caller session.
    ///   - opString: The op string of the operation.
    ///   - changes: The changes, given the caller as the sender.
    /// - Returns: The text of each change. A corrective for a call with no
    ///   caller, an id that names no session or more than one session, a
    ///   refusal of ``change(session:with:)``, or another error of the
    ///   directory.
    func answerChange(
        of id: String?, opString: String, _ changes: (SessionMessageSender) -> SessionChanges
    ) async -> String {
        await answer(asCallerOf: opString) { callerID in
            let changes = changes(.session(callerID))
            let target = try await sessionID(referencedBy: id, defaultingTo: callerID, scope: changes.scope)
            let changed = try await change(session: target, with: changes)
            sessions.noteChange(of: changed.summary, as: changes.noticeKind)
            return SessionsToolText.changed(changed.summary, by: changes, reasoningEffort: changed.reasoningEffort)
        }
    }
}
