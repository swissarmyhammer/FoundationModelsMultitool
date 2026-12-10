import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// The shared fixtures of the ``SessionsTool`` tests: the facts of each
/// registered session, the `op` payload of a call, and the caller session of a
/// stub run.
enum SessionsToolFixtures {
    /// The seconds from 1970 to ``fixedDate``: a time in January 2027.
    static let fixedSecondsSince1970: TimeInterval = 1_800_000_000

    /// The fixed time of each summary of a case.
    static let fixedDate = Date(timeIntervalSince1970: fixedSecondsSince1970)

    /// The working folder of each registered session.
    static let workingFolder = URL(fileURLWithPath: "/work/project")

    /// The agent id of each registered session.
    static let agentID = "coder"

    /// The flat filters of `list sessions`. `Query.sessions` has none of
    /// them: its `filter` is the one query text (^5aq3yh1 removes them from
    /// the tool).
    static let listFlatFilters: Set = [
        "cwd", "agent", "tag", "kind", "state", "parent", "startedBy", "includeRecorded",
    ]

    /// The display name of the agent of each registered session.
    static let agentName = "Coder"

    /// The folder that the launcher of ``directoryWithLauncher(agentIDs:)``
    /// gives a start with no folder and no starter.
    static let launcherFolder = URL(fileURLWithPath: "/work/agents")

    /// A directory whose launcher knows `agentIDs` and the default agent, with
    /// a fixed clock, so two directories stamp the same times.
    ///
    /// - Parameter agentIDs: The agent ids that the launcher knows, each as it
    ///   is written. ``agentID`` when not given.
    /// - Returns: The directory.
    static func directoryWithLauncher(agentIDs: [String] = [agentID]) -> InMemorySessionDirectory {
        InMemorySessionDirectory(
            launcher: InMemorySessionDirectory.Launcher(agentIDs: agentIDs, defaultWorkingDirectory: launcherFolder),
            now: { fixedDate })
    }

    /// A live, idle session, by default a root session of ``agentID`` in
    /// ``workingFolder``.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - tags: The tags of the session.
    ///   - title: The title of the session.
    ///   - agent: The agent id of the session, as it is written.
    ///   - folder: The working folder of the session.
    ///   - kind: The kind of the session. The default is a root session.
    ///   - parentID: The parent of a subagent, or the original of a fork.
    ///   - startedBy: The session that started this root session.
    ///   - pinnedAt: The time of the pin, or `nil` for a session that is not
    ///     pinned.
    ///   - lastUsedAt: The last time that a client opened the session, or
    ///     `nil` for a session that no client opened.
    /// - Returns: The summary.
    static func summary(
        id: ULID = ULID(),
        tags: Set<String> = [],
        title: String? = nil,
        agent: String = agentID,
        folder: URL = workingFolder,
        kind: SessionKind = .root,
        parentID: ULID? = nil,
        startedBy: ULID? = nil,
        pinnedAt: Date? = nil,
        lastUsedAt: Date? = nil
    ) -> SessionSummary {
        SessionSummary(
            id: id, agentID: agent, agentName: agentName, workingDirectory: folder, title: title, tags: tags,
            kind: kind, state: .idle, parentID: parentID, startedBy: startedBy, origin: .client, createdAt: fixedDate,
            updatedAt: fixedDate, isLive: true, pinnedAt: pinnedAt, lastUsedAt: lastUsedAt)
    }

    /// The summary of the session `id` in `directory`, which the case expects
    /// to exist.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - directory: The directory.
    /// - Returns: The summary.
    /// - Throws: An error when the directory does not hold the session.
    static func summary(of id: ULID, in directory: InMemorySessionDirectory) async throws -> SessionSummary {
        try #require(try await directory.summary(of: id))
    }

    /// An answer with no check in each cursor of a read of a transcript: the
    /// text `m4.<check>` of a cursor is `m4`. A test that compares the whole
    /// text of an answer does not depend on the hash of the check.
    ///
    /// - Parameter answer: The answer.
    /// - Returns: The answer with no check.
    static func withoutCursorChecks(_ answer: String) -> String {
        answer.replacing(#/(cursor [mt]\d+)\.[0-9a-f]+\./#) { "\($0.output.1)." }
    }

    /// The `op` payload of one operation with its fields.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - fields: The fields of the operation.
    /// - Returns: The payload.
    static func payload(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = [])
        -> GeneratedContent
    {
        GeneratedContent(properties: [("op", op)] + fields, uniquingKeysWith: { _, new in new })
    }

    /// The client id of the user that sends each message of
    /// ``sendUserMessages(_:to:in:)``.
    static let userClientID = "client-device"

    /// The text of each message of ``sendUserMessages(_:to:in:)``.
    static let userMessageText = "Please check the build."

    /// Sends `count` messages from the user ``userClientID`` to `recipient`.
    ///
    /// - Parameters:
    ///   - count: The count of the messages.
    ///   - recipient: The session that gets the messages.
    ///   - directory: The directory.
    /// - Returns: The ids of the messages, in the order of delivery.
    /// - Throws: What the directory throws, or an error when a send made no
    ///   message.
    static func sendUserMessages(
        _ count: Int, to recipient: ULID, in directory: InMemorySessionDirectory
    ) async throws -> [MailID] {
        var ids: [MailID] = []
        // A loop and not a `map`: each send awaits the directory.
        for _ in 0..<count {
            let receipts = try await directory.send(
                OutgoingSessionMessage(
                    from: .user(clientID: userClientID), to: .session(recipient), text: userMessageText))
            ids.append(try #require(receipts.first?.messageID))
        }
        return ids
    }

    /// Registers a session and sends `count` messages from the user
    /// ``userClientID`` to it.
    ///
    /// - Parameters:
    ///   - count: The number of the messages.
    ///   - directory: The directory.
    /// - Returns: The session and the ids of the messages, in the order of
    ///   delivery.
    /// - Throws: What the directory throws.
    static func sessionWithUserMessages(
        _ count: Int, in directory: InMemorySessionDirectory
    ) async throws -> (session: ULID, sent: [MailID]) {
        let target = summary()
        directory.register(target)
        return (target.id, try await sendUserMessages(count, to: target.id, in: directory))
    }

    /// The ids of the unread messages to `id`. The read does not mark them
    /// read.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - directory: The directory.
    /// - Returns: The ids, in the order of delivery.
    /// - Throws: What `inbox(of:markRead:)` throws.
    static func unreadIDs(to id: ULID, in directory: InMemorySessionDirectory) async throws -> [MailID] {
        try await directory.inbox(of: id, markRead: false).map(\.id)
    }

    /// The answer of an operation that ignored one key: the text of the
    /// operation, then the note of the operation tool of Extras on a new line.
    ///
    /// - Parameters:
    ///   - text: The text of the operation.
    ///   - key: The key that the operation ignored.
    ///   - opString: The op string of the operation.
    /// - Returns: The answer.
    /// - Throws: When the tool does not make, or when it has no operation
    ///   `opString`.
    static func answer(_ text: String, ignoring key: String, of opString: String) throws -> String {
        let operation = try #require(
            try SessionsTool(directory: InMemorySessionDirectory()).operationDescriptors.first {
                $0.opString == opString
            })
        let parameters = operation.parameters.map(\.name).joined(separator: ", ")
        return "\(text)\nignored: \(key) (this operation has no such parameter; it has: \(parameters))"
    }

    /// Runs `body` with the context of a stub run bound, after it registers a
    /// session with the id of that run in `directory`.
    ///
    /// - Parameters:
    ///   - directory: The directory that gets the caller session.
    ///   - title: The title of the caller session, or `nil` for none.
    ///   - folder: The working folder of the caller session.
    ///   - body: The work that runs as the caller, given the caller id.
    /// - Returns: What `body` returned.
    /// - Throws: What the stub run or `body` throws.
    static func asCaller<Result>(
        in directory: InMemorySessionDirectory, title: String? = nil, folder: URL = workingFolder,
        _ body: (ULID) async throws -> Result
    ) async throws -> Result {
        // The folder of the caller session is its working folder.
        try await withOuterRunContext(workingDirectory: folder) { context in
            directory.register(summary(id: context.sessionID, title: title, folder: folder))
            return try await ToolContext.$current.withValue(context) { try await body(context.sessionID) }
        }
    }
}

/// A form of the `id` of an operation that takes a session reference: the
/// cases that name a session other than the caller run once for each form.
enum SessionReferenceForm: String, CaseIterable, Sendable {
    /// The full id.
    case id
    /// `@` and the short id.
    case atShortID
    /// `@` and the slug.
    case atSlug

    /// The `id` text of this form for `summary`.
    ///
    /// - Parameter summary: The session.
    /// - Returns: The text.
    func text(for summary: SessionSummary) -> String {
        switch self {
        case .id:
            summary.id.ulidString
        case .atShortID:
            "@\(summary.shortID)"
        case .atSlug:
            "@\(summary.slug)"
        }
    }
}

extension SessionsTool {
    /// Runs one payload the way its caller reaches the operation: a model
    /// calls an operation of the model view through `call(arguments:)`, and
    /// a field of the `sessions` group runs a GraphQL-only operation through
    /// `perform(_:)`. A payload that neither resolves goes to `call`, which
    /// answers its corrective in band.
    ///
    /// - Parameter payload: The payload with the `op` key and the fields.
    /// - Returns: The answer of the operation, or the corrective text.
    /// - Throws: What the tool throws.
    func run(_ payload: GeneratedContent) async throws -> String {
        if operationDescriptor(for: payload) == nil, let answer = try? await perform(payload) {
            return answer
        }
        return try await call(arguments: payload)
    }
}
