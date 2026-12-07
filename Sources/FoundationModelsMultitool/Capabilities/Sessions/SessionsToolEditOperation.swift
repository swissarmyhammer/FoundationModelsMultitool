// `edit session` of the `sessions` tool, and the one code path of each change
// of the facts of a session (TestudoApp D250).
//
// `rename session`, `tag session`, `untag session`, `pin session`,
// `unpin session`, `archive session` and `unarchive session` each do a part of
// the work of `edit session`. Each one, and the mutation of each one, makes a
// ``SessionChanges`` and gives it to
// ``SessionsToolContext/change(session:with:)``. Thus each one gives the same
// result as the equal `edit session` call, and refuses a call with the same
// corrective.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// Changes the title, the tags, the pin and the archive state of a session
/// (`edit session`).
@Generable
@Operation(
    verb: "edit", noun: "session",
    description: """
        Change a session: its title, its tags, its pin and its archive state. It changes each field that you give, \
        and no other field.
        """)
struct EditSession {
    /// The session to change: its id, its short id or its slug.
    @Guide(description: SessionsToolText.editedSessionReference)
    var id: String?

    /// The new title.
    @Guide(description: "Optional. The new title.")
    var title: String?

    /// The full list of the tags after the call.
    @Guide(
        description: """
            Optional. The full list of the tags: a tag that is not in the list goes away, and an empty list removes \
            each tag.
            """)
    var tags: [String]?

    /// Whether the session is in the Pinned list.
    @Guide(description: "Optional. True to pin the session, false to unpin it.")
    var pinned: Bool?

    /// Whether the session is archived.
    @Guide(
        description: """
            Optional. `edit session`: true to archive the session, as `archive session` does, false to unarchive it; \
            it needs the id. `search sessions`: true to also search the archived sessions; the default is false.
            """)
    var archived: Bool?
}

extension EditSession {
    /// Changes each given field of the session `id`, or of the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: One text for each change, as the operation of only that
    ///   change gives it, or a corrective.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answerChange(of: id, opString: Self.opString) { caller in
            SessionChanges(
                title: title, tags: tags.map(SessionChanges.Tags.replace), pinned: pinned,
                archive: archived.map { SessionChanges.Archive(archived: $0, actor: caller) })
        }
    }
}

/// The changes of the facts of one session, as the call gives them. A field
/// that is `nil` does not change.
struct SessionChanges: Sendable {
    /// A change of the tags of a session.
    enum Tags: Sendable {
        /// Adds the tags, at least one.
        case add([String])

        /// Removes the tags, at least one.
        case remove([String])

        /// Makes the tags the full list. An empty list removes each tag.
        case replace([String])

        /// The tags to add to a session and the tags to remove from it.
        ///
        /// A text that is equal to a tag of the session is that tag, also when
        /// the tag is outside the tag rule. So each tag that a session has can
        /// stay and can go away.
        ///
        /// - Parameter current: The tags that the session has.
        /// - Returns: The tags to add and the tags to remove.
        /// - Throws: ``SessionsRefusal`` for a change that names no tag, but
        ///   not for an empty full list.
        func difference(from current: Set<String>) throws(SessionsRefusal) -> (added: Set<String>, removed: Set<String>)
        {
            switch self {
            case .add(let texts):
                return (try SessionsToolInput.tags(texts, of: current).subtracting(current), [])
            case .remove(let texts):
                return ([], try SessionsToolInput.tags(texts, of: current))
            case .replace(let texts):
                let tags = texts.isEmpty ? [] : try SessionsToolInput.tags(texts, of: current)
                return (tags.subtracting(current), current.subtracting(tags))
            }
        }
    }

    /// A change of the archive state of a session.
    struct Archive: Sendable {
        /// True to archive the session, false to unarchive it.
        let archived: Bool

        /// The session or the user that makes the change.
        let actor: SessionMessageSender
    }

    /// The new title, with any space around it.
    var title: String?

    /// The change of the tags.
    var tags: Tags?

    /// True to pin the session, false to unpin it.
    var pinned: Bool?

    /// The change of the archive state.
    var archive: Archive?

    /// True when the call changes the archive state and nothing else. Each
    /// client that sees a session can do this (D72). For each other change, an
    /// external client must own the session.
    var changesOnlyArchive: Bool {
        archive != nil && title == nil && tags == nil && pinned == nil
    }

    /// The sessions that a short id and a slug look at: the archived sessions
    /// for an unarchive (D204 (c)), and the other sessions for each other
    /// change.
    var scope: SessionsReferenceScope {
        archive?.archived == false ? .archived : .unarchived
    }
}

extension SessionsToolContext {
    /// Makes each change of `changes` on a session, for `edit session`, for
    /// each operation that does a part of its work, and for their mutations.
    ///
    /// It reads each value before the first write. The add of the tags is the
    /// first write, and the directory refuses a tag outside the tag rule there.
    /// The removal of a tag has no rule. Thus a value that is not valid changes
    /// nothing. The archive state is the last change, because an archive stops
    /// the turn of the session.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - changes: The changes.
    /// - Returns: The session after the call.
    /// - Throws: ``SessionsRefusal`` for a call with no change, a blank title,
    ///   a tag change with no tag, the archive of an archived session and the
    ///   unarchive of a session that is not archived;
    ///   `SessionDirectoryError.unknownSession` when no session has the id;
    ///   and each other error of the directory.
    func change(session target: ULID, with changes: SessionChanges) async throws -> SessionSummary {
        var summary = try await existingSummary(of: target)
        let title = try changes.title.map { text in
            try SessionsToolInput.requiredText(text, parameter: SessionsToolText.titleParameter)
        }
        let tags = try changes.tags?.difference(from: summary.tags)
        if let archive = changes.archive {
            try Self.requireChange(of: summary, by: archive)
        }
        guard title != nil || tags != nil || changes.pinned != nil || changes.archive != nil else {
            throw SessionsRefusal(.invalidSession, SessionsToolText.nothingToChange)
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
        if let archive = changes.archive {
            summary =
                archive.archived
                ? try await directory.archive(target, by: archive.actor)
                : try await directory.unarchive(target, by: archive.actor)
        }
        return summary
    }

    /// Checks that a change of the archive state changes the session.
    ///
    /// - Parameters:
    ///   - summary: The session before the change.
    ///   - archive: The change.
    /// - Throws: ``SessionsRefusal`` for the archive of an archived session
    ///   and for the unarchive of a session that is not archived (D204 (c)).
    private static func requireChange(
        of summary: SessionSummary, by archive: SessionChanges.Archive
    ) throws(SessionsRefusal) {
        guard (summary.state == .archived) == archive.archived else {
            return
        }
        throw archive.archived
            ? SessionsRefusal(.archivedSession, SessionsToolText.archivedAlready(summary.id))
            : SessionsRefusal(.notArchived, SessionsToolText.notArchived(summary.id))
    }

    /// Changes the session `id`, or the caller session, for the caller session,
    /// and answers the text of each change.
    ///
    /// - Parameters:
    ///   - id: The session reference, or `nil` for the caller session. A change
    ///     of the archive state needs a reference.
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
            guard id != nil || changes.archive == nil else {
                throw SessionsRefusal(.invalidSession, SessionsToolText.noArchiveTarget)
            }
            let target = try await sessionID(referencedBy: id, defaultingTo: callerID, scope: changes.scope)
            return SessionsToolText.changed(try await change(session: target, with: changes), by: changes)
        }
    }
}
