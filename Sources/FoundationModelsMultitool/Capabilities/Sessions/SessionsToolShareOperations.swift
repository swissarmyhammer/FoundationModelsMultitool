// The share of a session as a noun of the `sessions` tool (D208 (k), D100:
// the agent can do what the UI can do, TestudoApp D250): `show share`,
// `add share`, `edit share` and `remove share`. The key of a share is the id of
// its session.
//
// `add share` shares a session as a read-only link, `edit share` changes the
// options and takes a new snapshot of the session, and `remove share` stops
// the share. `unshare session` is an alias of `remove share`. Each answer
// gives the URL and the state of the share, never the content. The host gives
// the share through a ``SessionSharer``. With no sharer, each operation gives
// the corrective of the code `SHARING_UNAVAILABLE`.
//
// The `id` takes each form of the one resolver of D199 (d), and the default
// is the caller session: each operation acts for the caller session, as the
// export does. The operations ask for no extra approval (Q80): they run under
// the normal permission rules (D3). Each error is a corrective text, never a
// thrown model error. A share always stays updated (D224 of TestudoApp):
// no operation has an option to stop the updates.
//
// The share steps are static functions of ``SessionsToolContext``, so the
// mutations of the `sessions` endpoint use the same steps and the same
// correctives.
//
// A share publishes the content of a session as an iCloud link outside the
// Mac, so each change gives the person a notice (D78 (c)) after the write:
// `add share` gives `added`, `edit share` gives `changed`, and `remove share`
// gives `deletedForGood`, because the stop of a share has no undo.
//
// The share is in iCloud, so each of the four operations has the fact
// `network`: `show share` asks the host for the state of the share now.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import ULID

/// What a share operation did to the share of a session, for the first
/// sentence of its answer.
enum SessionShareChange: Sendable, Equatable {
    /// `show share` read the share, and changed nothing.
    case shown

    /// `add share` made a new share.
    case new

    /// `edit share` took a new snapshot, with the options of the call.
    case updated
}

/// Shows the share of a session (`show share`).
@Generable
@Operation(
    verb: "show", noun: "share",
    description: """
        Show the share of a session: its link and its state, not the content. A session with no share gives \
        NOT_SHARED.
        """, isReadOnly: true, facts: [.read, .network], exposure: .graphQL)
struct ShowShare {
    /// The shared session: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?
}

extension ShowShare {
    /// Shows the share of the session `id`, or of the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The link and the state of the share. A corrective for a
    ///   call with no caller, a server with no sharer, an id that names no
    ///   session that the caller can see, a session with no share, and a
    ///   sharer that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let sharer = try SessionsToolContext.requiredSharer(context.sharer)
            let target = try await context.sessionID(referencedBy: id, defaultingTo: callerID)
            let share = try await SessionsToolContext.requiredShare(of: target, from: sharer)
            return SessionsToolText.shareAnswer(share, of: target, change: .shown)
        }
    }
}

/// Shares a session as a read-only link (`add share`).
@Generable
@Operation(
    verb: "add", noun: "share",
    description: """
        Share a session as a read-only link, which by default lets anyone with the link read all its content, also \
        its later turns. It uses iCloud sharing. The content has the thoughts and the tool output, if you do not \
        leave them out. Gives the link and the state of the share, not the content. A session that has a share \
        already gives SHARE_EXISTS and its link, with no change. A private share is usable only after the owner \
        invites people with the command Share Session… of the Session menu, because this tool cannot invite a person.
        """, facts: [.read, .change, .send, .network], exposure: .graphQL)
struct AddShare {
    /// The session to share: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// True to put the thoughts of the agent in the share.
    @Guide(description: "Optional. True to put the thoughts of the agent in the share. The default is true.")
    var thoughts: Bool?

    /// True to put the output of the tool calls in the share.
    @Guide(description: "Optional. True to put the output of the tool calls in the share. The default is true.")
    var toolOutput: Bool?

    /// True when anyone with the link can open the share.
    @Guide(
        description: """
            Optional. True when anyone with the link can open the share. False when only the people that the user \
            invites can open it. The default is true.
            """)
    var anyoneWithLink: Bool?
}

extension AddShare {
    /// Shares the session `id`, or the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The link and the state of the share. A corrective for a
    ///   call with no caller, a server with no sharer, an id that names no
    ///   session that the caller can see, a session that has a share, and a
    ///   sharer that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let sharer = try SessionsToolContext.requiredSharer(context.sharer)
            let target = try await context.sessionID(referencedBy: id, defaultingTo: callerID)
            let options = SessionShareOptions(
                thoughts: thoughts, toolOutput: toolOutput, anyoneWithLink: anyoneWithLink)
            let share = try await context.sessions.notingShareChange(of: target, as: .added) {
                try await SessionsToolContext.addShare(of: target, options: options, with: sharer)
            }
            return SessionsToolText.shareAnswer(
                share, of: target, change: .new, askedAnyoneWithLink: options.anyoneWithLink)
        }
    }
}

/// Changes the options of the share of a session and takes a new snapshot
/// (`edit share`). The verbs `update`, `change` and `refresh` are its aliases.
@Generable
@Operation(
    verb: "edit", noun: "share",
    description: """
        Replace the content of the share of a session with the session now, with the options that you give; the \
        other options stay. An edit with no option only takes a new snapshot. The link does not change. Gives the \
        link and the state of the share, not the content.
        """, facts: [.read, .change, .send, .network], exposure: .graphQL)
struct EditShare {
    /// The shared session: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?

    /// True to put the thoughts of the agent in the share.
    @Guide(description: "Optional. True to put the thoughts of the agent in the share, false to leave them out.")
    var thoughts: Bool?

    /// True to put the output of the tool calls in the share.
    @Guide(
        description: "Optional. True to put the output of the tool calls in the share, false to leave it out.")
    var toolOutput: Bool?

    /// True when anyone with the link can open the share.
    @Guide(
        description: """
            Optional. True when anyone with the link can open the share. False when only the people that the user \
            invites can open it.
            """)
    var anyoneWithLink: Bool?
}

extension EditShare {
    /// Changes and updates the share of the session `id`, or of the caller
    /// session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The link and the state of the share. A corrective for a
    ///   call with no caller, a server with no sharer, an id that names no
    ///   session that the caller can see, a session with no share, and a
    ///   sharer that fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let sharer = try SessionsToolContext.requiredSharer(context.sharer)
            let target = try await context.sessionID(referencedBy: id, defaultingTo: callerID)
            let changes = SessionShareChanges(
                thoughts: thoughts, toolOutput: toolOutput, anyoneWithLink: anyoneWithLink)
            let share = try await context.sessions.notingShareChange(of: target, as: .changed) {
                try await SessionsToolContext.editShare(of: target, with: changes, sharer: sharer)
            }
            return SessionsToolText.shareAnswer(
                share, of: target, change: .updated, askedAnyoneWithLink: anyoneWithLink)
        }
    }
}

/// Stops the share of a session (`remove share`). `unshare session` is its
/// alias.
@Generable
@Operation(
    verb: "remove", noun: "share",
    description: """
        Stop the share of a session with no undo: its link opens nothing, and a new share has a new link. Copies that \
        people saved stay.
        """, facts: [.read, .change, .delete, .network], exposure: .graphQL)
struct RemoveShare {
    /// The shared session: its id, its short id or its slug.
    @Guide(description: SessionsToolText.optionalSessionReference)
    var id: String?
}

extension RemoveShare {
    /// Stops the share of the session `id`, or of the caller session.
    ///
    /// - Parameter context: The shared context of the tool.
    /// - Returns: The line that the share stopped. A corrective for a call
    ///   with no caller, a server with no sharer, an id that names no session
    ///   that the caller can see, a session with no share, and a sharer that
    ///   fails.
    func execute(in context: SessionsToolContext) async throws -> String {
        await context.answer(asCallerOf: Self.opString) { callerID in
            let sharer = try SessionsToolContext.requiredSharer(context.sharer)
            let target = try await context.sessionID(referencedBy: id, defaultingTo: callerID)
            try await context.sessions.notingShareChange(of: target, as: .deletedForGood) {
                try await SessionsToolContext.removeShare(of: target, with: sharer)
            }
            return SessionsToolText.sharingStopped(target)
        }
    }
}

/// The options that an `edit share` changes. An option that is `nil` stays.
struct SessionShareChanges: Sendable, Equatable {
    /// True to put the thoughts in the share, false to leave them out.
    let thoughts: Bool?

    /// True to put the tool output in the share, false to leave it out.
    let toolOutput: Bool?

    /// True when anyone with the link can open the share.
    let anyoneWithLink: Bool?

    /// The options of a share after this change, which always stays updated
    /// (D224 of TestudoApp): a share that was saved with `keepUpdated` false
    /// before D224 also stays updated after this.
    ///
    /// - Parameter options: The options of the share before the change.
    /// - Returns: The options after the change.
    func applied(to options: SessionShareOptions) -> SessionShareOptions {
        var changed = options
        changed.includeThoughts = thoughts ?? options.includeThoughts
        changed.includeToolOutput = toolOutput ?? options.includeToolOutput
        changed.anyoneWithLink = anyoneWithLink ?? options.anyoneWithLink
        changed.keepUpdated = true
        return changed
    }
}

extension SessionShareOptions {
    /// The options of a share call: each option that the call gives, and
    /// ``defaults`` for each option that it does not give.
    ///
    /// - Parameters:
    ///   - thoughts: True to put the thoughts in the share, or `nil`.
    ///   - toolOutput: True to put the tool output in the share, or `nil`.
    ///   - anyoneWithLink: True when anyone with the link can open the share,
    ///     or `nil`.
    init(thoughts: Bool?, toolOutput: Bool?, anyoneWithLink: Bool?) {
        let defaults = Self.defaults
        self.init(
            includeThoughts: thoughts ?? defaults.includeThoughts,
            includeToolOutput: toolOutput ?? defaults.includeToolOutput,
            anyoneWithLink: anyoneWithLink ?? defaults.anyoneWithLink)
    }
}

extension SessionsToolContext {
    /// The sharer of the host, for a share call.
    ///
    /// The share operations and the share mutations of the `sessions`
    /// endpoint refuse a call with no sharer with this one refusal.
    ///
    /// - Parameter sharer: The sharer of the host, or `nil`.
    /// - Returns: The sharer.
    /// - Throws: ``SessionsRefusal`` with the code `SHARING_UNAVAILABLE` when
    ///   `sharer` is `nil`.
    static func requiredSharer(_ sharer: (any SessionSharer)?) throws(SessionsRefusal) -> any SessionSharer {
        guard let sharer else {
            throw SessionsRefusal(.sharingUnavailable, SessionsToolText.noSharer)
        }
        return sharer
    }

    /// Shares a session: the one share step of `add share` and of the
    /// `addShare` mutation.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - options: The options of the new share.
    ///   - sharer: The sharer of the host.
    /// - Returns: The new share.
    /// - Throws: ``SessionsRefusal`` with the code `SHARE_EXISTS` when the
    ///   session has a share, or `SHARE_FAILED` when the sharer fails.
    static func addShare(
        of target: ULID, options: SessionShareOptions, with sharer: any SessionSharer
    ) async throws(SessionsRefusal) -> SessionShare {
        if let existing = try await existingShare(of: target, from: sharer) {
            throw SessionsRefusal(.shareExists, SessionsToolText.shareExists(existing, of: target))
        }
        return try await sharerResult(of: .share, for: target) { try await sharer.share(target, options: options) }
    }

    /// Changes the options of the share of a session and replaces its
    /// snapshot: the one edit step of `edit share` and of the `updateShare`
    /// mutation.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - changes: The options to change.
    ///   - sharer: The sharer of the host.
    /// - Returns: The updated share.
    /// - Throws: ``SessionsRefusal`` with the code `NOT_SHARED` when the
    ///   session has no share, or `SHARE_FAILED` when the sharer fails.
    static func editShare(
        of target: ULID, with changes: SessionShareChanges, sharer: any SessionSharer
    ) async throws(SessionsRefusal) -> SessionShare {
        let options = changes.applied(to: try await requiredShare(of: target, from: sharer).options)
        return try await sharerResult(of: .update, for: target) { try await sharer.update(target, options: options) }
    }

    /// Stops the share of a session: the one stop step of `remove share` and
    /// of the `removeShare` mutation.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - sharer: The sharer of the host.
    /// - Throws: ``SessionsRefusal`` with the code `NOT_SHARED` when the
    ///   session has no share, or `SHARE_FAILED` when the sharer fails.
    static func removeShare(of target: ULID, with sharer: any SessionSharer) async throws(SessionsRefusal) {
        _ = try await requiredShare(of: target, from: sharer)
        try await sharerResult(of: .stop, for: target) { try await sharer.stop(target) }
    }

    /// The share of a session, which must exist.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - sharer: The sharer of the host.
    /// - Returns: The share.
    /// - Throws: ``SessionsRefusal`` with the code `NOT_SHARED` when the
    ///   session has no share, or `SHARE_FAILED` when the sharer fails.
    static func requiredShare(
        of target: ULID, from sharer: any SessionSharer
    ) async throws(SessionsRefusal) -> SessionShare {
        guard let share = try await existingShare(of: target, from: sharer) else {
            throw SessionsRefusal(.notShared, SessionsToolText.notShared(target))
        }
        return share
    }

    /// The share of a session, if it has one: the one read of the share
    /// steps, and of the `share` field of a session of the `sessions`
    /// endpoint.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - sharer: The sharer of the host.
    /// - Returns: The share, or `nil`.
    /// - Throws: ``SessionsRefusal`` with the code `SHARE_FAILED` when the
    ///   sharer fails.
    static func existingShare(
        of target: ULID, from sharer: any SessionSharer
    ) async throws(SessionsRefusal) -> SessionShare? {
        try await sharerResult(of: .read, for: target) { try await sharer.share(of: target) }
    }

    /// The result of one call of the sharer. Each error of the sharer
    /// becomes the one refusal of a failed share.
    ///
    /// - Parameters:
    ///   - step: What the call does, which decides the corrective.
    ///   - target: The session of the call.
    ///   - call: The call of the sharer.
    /// - Returns: What `call` gave.
    /// - Throws: ``SessionsRefusal`` with the code `SHARE_FAILED` when
    ///   `call` throws.
    private static func sharerResult<Value: Sendable>(
        of step: SessionSharerStep, for target: ULID, _ call: () async throws -> Value
    ) async throws(SessionsRefusal) -> Value {
        do {
            return try await call()
        } catch {
            throw SessionsRefusal(.shareFailed, SessionsToolText.shareFailed(target, step: step, error: error))
        }
    }
}
