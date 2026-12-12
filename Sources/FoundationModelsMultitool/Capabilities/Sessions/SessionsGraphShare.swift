// The share of a session in the `sessions` GraphQL endpoint (D208 (k),
// TestudoApp D250): the query `share(id:)`, the `share` field of a session,
// the mutations `addShare`, `updateShare` and `removeShare`, their types, and
// the sharer that the endpoint keeps. The key of a share is the id of its
// session.
//
// The field and the mutations call the share steps of `SessionsToolContext`,
// thus the tool ops and the mutations share one rule and one corrective, and
// the same codes: `SHARING_UNAVAILABLE`, `NOT_SHARED` and `SHARE_FAILED`.
//
// A change of a share is an event of the change feed of its session. The
// directory does not know about a share, so the endpoint keeps the sharer of
// the host inside a `SessionsGraphRecordingSharer`: each share, update and
// stop that succeeds records one `changed` entry of its session. The tool and
// the endpoint read the same recording sharer, so a tool op and a mutation
// each record the entry.
//
// A share publishes the content of a session as an iCloud link outside the
// Mac, so a model's share change gives the person a notice (D78 (c)) after
// the write: `added`, `changed` and `deletedForGood`, as the tool ops do. A
// person's own change gives none.

import Foundation
import FoundationModelsExtras
import Graphiti
import ULID

// MARK: - The recording sharer

/// The sharer that the `sessions` endpoint keeps: it calls the sharer of the
/// host, and records one `changed` entry of the session in the change log
/// after each share, update and stop that succeeds.
///
/// A call that fails records nothing, and a read of a share records nothing.
struct SessionsGraphRecordingSharer: SessionSharer {
    /// The sharer of the host.
    let base: any SessionSharer

    /// The recorder of the change log of the endpoint.
    let recorder: SessionsGraphChangeRecorder

    /// Shares the session with the sharer of the host, and records the
    /// change.
    ///
    /// - Parameters:
    ///   - session: The id of the session.
    ///   - options: The content and the state of the share.
    /// - Returns: The new share.
    /// - Throws: What the sharer of the host throws.
    func share(_ session: ULID, options: SessionShareOptions) async throws -> SessionShare {
        try await recordingChange(of: session) { try await base.share(session, options: options) }
    }

    /// Updates the share with the sharer of the host, and records the
    /// change.
    ///
    /// - Parameters:
    ///   - session: The id of the session.
    ///   - options: The options of the share after the update.
    /// - Returns: The updated share.
    /// - Throws: What the sharer of the host throws.
    func update(_ session: ULID, options: SessionShareOptions) async throws -> SessionShare {
        try await recordingChange(of: session) { try await base.update(session, options: options) }
    }

    /// Stops the share with the sharer of the host, and records the change.
    ///
    /// - Parameter session: The id of the session.
    /// - Throws: What the sharer of the host throws.
    func stop(_ session: ULID) async throws {
        try await recordingChange(of: session) { try await base.stop(session) }
    }

    /// The share of a session, from the sharer of the host.
    ///
    /// - Parameter session: The id of the session.
    /// - Returns: The share, or `nil` when the session has no share.
    /// - Throws: What the sharer of the host throws.
    func share(of session: ULID) async throws -> SessionShare? {
        try await base.share(of: session)
    }

    /// The share changes from outside of the sharer of the host.
    ///
    /// - Returns: The stream of the sharer of the host.
    func shareChanges() -> AsyncStream<ULID> {
        base.shareChanges()
    }

    /// Runs one change of a share, and records one `changed` entry of the
    /// session when the change succeeds.
    ///
    /// - Parameters:
    ///   - session: The session of the change.
    ///   - change: The call of the sharer of the host.
    /// - Returns: What `change` gave.
    /// - Throws: What `change` throws. Then the step records nothing.
    private func recordingChange<Value: Sendable>(
        of session: ULID, _ change: () async throws -> Value
    ) async throws -> Value {
        let value = try await change()
        await recorder.record(.changed, of: session)
        return value
    }
}

// MARK: - The types

/// The `SessionShare` type: the link and the state of the share of a
/// session, never its content.
struct SessionsGraphShare: Sendable {
    /// The id of the shared session: the key of the share.
    let id: ToolkitID

    /// The link of the share.
    let url: String

    /// True when anyone with the link can open the share now.
    let anyoneWithLink: Bool

    /// True when the share has the thoughts of the agent.
    let thoughts: Bool

    /// True when the share has the output of the tool calls.
    let toolOutput: Bool

    /// The time of the snapshot of the share.
    let updatedAt: DateTime

    /// Makes the type of a share.
    ///
    /// - Parameters:
    ///   - share: The share that the sharer gave.
    ///   - session: The shared session.
    init(_ share: SessionShare, of session: ULID) {
        id = ToolkitID(session.ulidString)
        url = share.url.absoluteString
        anyoneWithLink = share.anyoneWithLink
        thoughts = share.options.includeThoughts
        toolOutput = share.options.includeToolOutput
        updatedAt = DateTime(share.updatedAt)
    }
}

/// The arguments of `Query.share`.
struct SessionsGraphShareArguments: Codable, Sendable {
    /// The shared session: a reference, as the tool reads it.
    let id: ToolkitID
}

/// The input of `Mutation.addShare`. Each option that a call does not give
/// has its value of ``SessionShareOptions/defaults``.
struct SessionsGraphAddShareInput: Codable, Sendable {
    /// The session to share: a reference, as the tool reads it, or `nil` for
    /// the caller session.
    let id: ToolkitID?

    /// True to put the thoughts of the agent in the share, or `nil`.
    let thoughts: Bool?

    /// True to put the output of the tool calls in the share, or `nil`.
    let toolOutput: Bool?

    /// True when anyone with the link can open the share, or `nil`.
    let anyoneWithLink: Bool?
}

/// The input of `Mutation.updateShare`. Each option that a call does not give
/// stays.
struct SessionsGraphUpdateShareInput: Codable, Sendable {
    /// The shared session: a reference, as the tool reads it, or `nil` for the
    /// caller session.
    let id: ToolkitID?

    /// True to put the thoughts of the agent in the share, false to leave
    /// them out, or `nil`.
    let thoughts: Bool?

    /// True to put the output of the tool calls in the share, false to leave
    /// it out, or `nil`.
    let toolOutput: Bool?

    /// True when anyone with the link can open the share, or `nil`.
    let anyoneWithLink: Bool?
}

/// The input of `Mutation.removeShare`.
struct SessionsGraphRemoveShareInput: Codable, Sendable {
    /// The shared session: a reference, as the tool reads it, or `nil` for the
    /// caller session.
    let id: ToolkitID?
}

/// The `RemoveSharePayload` object of `Mutation.removeShare`: the id, and the
/// share after the remove, which is always null.
struct SessionsGraphRemoveSharePayload: Sendable {
    /// The id of the session whose share stopped.
    let id: ToolkitID

    /// The share after the remove: always `nil`.
    let share: SessionsGraphShare? = nil
}

// MARK: - The resolvers

extension SessionsGraphSession {
    /// Resolves `Session.share`: the share of this session from the sharer
    /// of the endpoint, or `nil` when the session has no share.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the sharer.
    ///   - arguments: No argument.
    /// - Returns: The share, or `nil`.
    /// - Throws: ``SessionsRefusal`` with the code `SHARING_UNAVAILABLE` when
    ///   the endpoint has no sharer, or `SHARE_FAILED` when the sharer fails;
    ///   each with the corrective of the share operations.
    func share(context: SessionsGraphContext, arguments _: NoArguments) async throws -> SessionsGraphShare? {
        let sharer = try SessionsToolContext.requiredSharer(context.sharer)
        return try await SessionsToolContext.existingShare(of: sessionID, from: sharer).map { share in
            SessionsGraphShare(share, of: sessionID)
        }
    }
}

extension SessionsGraphResolver {
    /// Resolves `Query.share`: the share of a session that the viewer can
    /// see, as `show share` reads it.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The reference of the session.
    /// - Returns: The share, or `nil` when the session has no share, or when
    ///   the reference names no session that the viewer can see.
    /// - Throws: ``SessionsRefusal`` with the code `SHARING_UNAVAILABLE` when
    ///   the endpoint has no sharer, for a reference that names more than one
    ///   session, or `SHARE_FAILED` when the sharer fails.
    func share(
        context: SessionsGraphContext, arguments: SessionsGraphShareArguments
    ) async throws -> SessionsGraphShare? {
        let sharer = try SessionsToolContext.requiredSharer(context.sharer)
        let session: SessionsGraphSession?
        do {
            session = try await SessionsGraphSession.visible(context.referencedSession(arguments.id), in: context)
        } catch let refusal as SessionsRefusal where refusal.kind == .notFound {
            return nil
        }
        guard let target = session?.sessionID else {
            return nil
        }
        return try await SessionsToolContext.existingShare(of: target, from: sharer).map { share in
            SessionsGraphShare(share, of: target)
        }
    }

    /// Resolves `Mutation.addShare`: shares a session that the viewer owns.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The new share.
    /// - Throws: The coded error of a refusal, `SHARE_EXISTS` for a session
    ///   that has a share, and each other error of the directory.
    func addShare(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphAddShareInput>
    ) async throws -> SessionsGraphShare {
        let input = arguments.input
        let options = SessionShareOptions(
            thoughts: input.thoughts, toolOutput: input.toolOutput, anyoneWithLink: input.anyoneWithLink)
        return try await Self.shareChange(of: .addShare, noted: .added, on: input.id, in: context) { target, sharer in
            SessionsGraphShare(
                try await SessionsToolContext.addShare(of: target, options: options, with: sharer), of: target)
        }
    }

    /// Resolves `Mutation.updateShare`: changes the options of the share of a
    /// session that the viewer owns, and replaces its snapshot.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The updated share.
    /// - Throws: The coded error of a refusal, `NOT_SHARED` for a session with
    ///   no share, and each other error of the directory.
    func updateShare(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphUpdateShareInput>
    ) async throws -> SessionsGraphShare {
        let input = arguments.input
        let changes = SessionShareChanges(
            thoughts: input.thoughts, toolOutput: input.toolOutput, anyoneWithLink: input.anyoneWithLink)
        return try await Self.shareChange(
            of: .updateShare, noted: .changed, on: input.id, in: context
        ) { target, sharer in
            SessionsGraphShare(
                try await SessionsToolContext.editShare(of: target, with: changes, sharer: sharer), of: target)
        }
    }

    /// Resolves `Mutation.removeShare`: stops the share of a session that the
    /// viewer owns.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The input object.
    /// - Returns: The id of the session, and no share.
    /// - Throws: The coded error of a refusal, `NOT_SHARED` for a session with
    ///   no share, and each other error of the directory.
    func removeShare(
        context: SessionsGraphContext, arguments: SessionsGraphMutationArguments<SessionsGraphRemoveShareInput>
    ) async throws -> SessionsGraphRemoveSharePayload {
        try await Self.shareChange(
            of: .removeShare, noted: .deletedForGood, on: arguments.input.id, in: context
        ) { target, sharer in
            try await SessionsToolContext.removeShare(of: target, with: sharer)
            return SessionsGraphRemoveSharePayload(id: ToolkitID(target.ulidString))
        }
    }

    /// Runs the change of a share mutation on the session of an id argument,
    /// which the viewer must own (section 11.3). The actor comes first, as
    /// for a fork, then the sharer, as in the tool op, then the session.
    /// After the write, a model's change gives the person a notice (D78 (c)).
    ///
    /// - Parameters:
    ///   - mutation: The mutation, for the corrective of a call with no
    ///     caller session.
    ///   - kind: The kind of the notice of the change.
    ///   - id: The id argument, or `nil` for the caller session.
    ///   - context: The context of the call.
    ///   - change: The share step, given the session id and the sharer.
    /// - Returns: What `change` gives.
    /// - Throws: The coded error of a refusal, and each other error of the
    ///   directory.
    private static func shareChange<Value: Sendable>(
        of mutation: SessionsGraphMutation, noted kind: PersonNotice.Kind, on id: ToolkitID?,
        in context: SessionsGraphContext,
        _ change: (ULID, any SessionSharer) async throws -> Value
    ) async throws -> Value {
        try await coding {
            _ = try context.actor(of: mutation)
            let sharer = try SessionsToolContext.requiredSharer(context.sharer)
            let summary = try await context.existingSummary(try await context.targetSession(id, of: mutation))
            let value = try await change(summary.id, sharer)
            context.sessions.noteShareChange(of: summary, as: kind)
            return value
        }
    }
}

// MARK: - The schema

extension SessionsGraphAPI {
    /// The text of the description of the `id` of a share input.
    private static let shareIDDescription =
        "The session: its id in any letter case or its short id, with or without @, or @ and its slug. An id of a "
        + "session that you cannot see is NOT_FOUND. \(callerIDDescription)"

    /// The text of the rule of each share field with no sharer.
    private static let noSharerRule = "SHARING_UNAVAILABLE when this server cannot share a session."

    /// The `SessionShare` type.
    ///
    /// - Returns: The type.
    static func shareType() -> SchemaType {
        Type(SessionsGraphShare.self, as: "SessionShare") {
            Field("id", at: \.id).description("The id of the shared session: the key of the share.")
            Field("url", at: \.url).description("The link of the share.")
            Field("anyoneWithLink", at: \.anyoneWithLink)
                .description(
                    "The actual access: true when anyone with the link can open the share now, false when only the "
                        + "invited people can. It can be different from the anyoneWithLink of the input: a share of "
                        + "the session that exists keeps its access.")
            Field("thoughts", at: \.thoughts).description("True when the share has the thoughts of the agent.")
            Field("toolOutput", at: \.toolOutput).description("True when the share has the output of the tool calls.")
            Field("updatedAt", at: \.updatedAt).description("The time of the snapshot of the share.")
        }
        .description("The link and the state of the share of a session over iCloud sharing, never its content.")
    }

    /// The `RemoveSharePayload` type.
    ///
    /// - Returns: The type.
    static func removeSharePayloadType() -> SchemaType {
        Type(SessionsGraphRemoveSharePayload.self, as: "RemoveSharePayload") {
            Field("id", at: \.id).description("The id of the session whose share stopped.")
            Field("share", at: \.share).description("The share after the remove: always null.")
        }
        .description("The result of removeShare.")
    }

    /// The `AddShareInput` input object.
    ///
    /// - Returns: The input object.
    static func addShareInput() -> SchemaType {
        let defaults = SessionShareOptions.defaults
        return Input(SessionsGraphAddShareInput.self, as: SessionsGraphMutation.addShare.inputName) {
            InputField("id", at: \.id).description(shareIDDescription)
            InputField("thoughts", at: \.thoughts)
                .defaultValue(defaults.includeThoughts)
                .description("True to put the thoughts of the agent in the share.")
            InputField("toolOutput", at: \.toolOutput)
                .defaultValue(defaults.includeToolOutput)
                .description("True to put the output of the tool calls in the share.")
            InputField("anyoneWithLink", at: \.anyoneWithLink)
                .defaultValue(defaults.anyoneWithLink)
                .description("True when anyone with the link can open the share. False: only the invited people.")
        }
        .description(
            "The session to share, or none for your own, and the options of the new share. Each option that you do "
                + "not give has its default. A share always stays updated.")
    }

    /// The `UpdateShareInput` input object.
    ///
    /// - Returns: The input object.
    static func updateShareInput() -> SchemaType {
        Input(SessionsGraphUpdateShareInput.self, as: SessionsGraphMutation.updateShare.inputName) {
            InputField("id", at: \.id).description(shareIDDescription)
            InputField("thoughts", at: \.thoughts)
                .description("True to put the thoughts of the agent in the share, false to leave them out.")
            InputField("toolOutput", at: \.toolOutput)
                .description("True to put the output of the tool calls in the share, false to leave it out.")
            InputField("anyoneWithLink", at: \.anyoneWithLink)
                .description("True when anyone with the link can open the share. False: only the invited people.")
        }
        .description(
            "The shared session, or none for your own, and the options to change. An option that is absent or null "
                + "stays.")
    }

    /// The `RemoveShareInput` input object.
    ///
    /// - Returns: The input object.
    static func removeShareInput() -> SchemaType {
        Input(SessionsGraphRemoveShareInput.self, as: SessionsGraphMutation.removeShare.inputName) {
            InputField("id", at: \.id).description(shareIDDescription)
        }
        .description("The shared session whose share to stop, or none for your own session.")
    }

    /// The `Query.share` field.
    ///
    /// - Returns: The field.
    static func shareField() -> FieldComponent<SessionsGraphResolver, SessionsGraphContext> {
        Field("share", at: SessionsGraphResolver.share) {
            Argument("id", at: \.id).description(
                "The session: its id in any letter case, its short id, or @ and its slug.")
        }
        .description(
            "The share of a session: its link and its state, not the content. Null when the session has no share, "
                + "or when the id names no session that you can see. \(noSharerRule)")
    }

    /// The fields of the share mutations, in the order of
    /// ``SessionsGraphMutation/all``.
    ///
    /// - Returns: The fields.
    static func shareMutationFields() -> [SchemaField] {
        [
            mutationField(
                .addShare, at: SessionsGraphResolver.addShare,
                input: "The session, or none for your own, and the options of the share.",
                description: "Shares a session as a read-only link over iCloud sharing. With no id, it shares your "
                    + "own session. A session that has a share gives SHARE_EXISTS, with no change. Gives the share: "
                    + "the link and the state, not the content. "
                    + noSharerRule),
            mutationField(
                .updateShare, at: SessionsGraphResolver.updateShare,
                input: "The shared session, or none for your own, and the options to change.",
                description: "Changes the options of the share of a session, or of your own session with no id, and "
                    + "replaces its content with the session now. An input with only the id takes a new snapshot. The "
                    + "link does not change. A session with no share gives NOT_SHARED. Gives the share. "
                    + noSharerRule),
            mutationField(
                .removeShare, at: SessionsGraphResolver.removeShare,
                input: "The shared session, or none for your own.",
                description: "Stops the share of a session, or of your own session with no id, with no undo: its link "
                    + "opens nothing, and a new share has a new link. Copies that people saved stay. A session with "
                    + "no share gives NOT_SHARED. Gives the id. \(noSharerRule)"),
        ]
    }
}
