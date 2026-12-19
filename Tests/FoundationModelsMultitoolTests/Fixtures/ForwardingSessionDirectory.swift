import Foundation
import FoundationModelsExtras
import Synchronization
import ULID

/// Counts the reads of a session directory.
final class SessionDirectoryReads: Sendable {
    /// The number of reads.
    private let storedCount = Mutex(0)

    /// The number of the calls of `sessions(matching:)` and `summary(of:)`.
    var count: Int { storedCount.withLock { $0 } }

    /// Counts one read.
    func add() {
        storedCount.withLock { $0 += 1 }
    }
}

/// Records the sessions that a caller asked a session directory to change.
final class SessionDirectoryTargets: Sendable {
    /// The ids.
    private let storedIDs = Mutex<[ULID]>([])

    /// The id of the session of each change and of the source of each fork, the
    /// oldest first.
    var ids: [ULID] { storedIDs.withLock { $0 } }

    /// Records one change.
    ///
    /// - Parameter id: The session.
    func add(_ id: ULID) {
        storedIDs.withLock { $0.append(id) }
    }
}

/// Records the start requests that a caller sent to a session directory.
final class SessionDirectoryStartRequests: Sendable {
    /// The requests.
    private let storedRequests = Mutex<[SessionStartRequest]>([])

    /// Each request of `start(_:)`, the oldest first.
    var requests: [SessionStartRequest] { storedRequests.withLock { $0 } }

    /// Records one request.
    ///
    /// - Parameter request: The request.
    func add(_ request: SessionStartRequest) {
        storedRequests.withLock { $0.append(request) }
    }
}

/// Records the page requests that a caller sent to a session directory.
final class SessionDirectoryPageRequests: Sendable {
    /// One request of a page of messages.
    struct Request: Equatable, Sendable {
        /// The delivery number after which the page starts, or `nil` for the
        /// first page.
        let after: UInt64?

        /// The most messages of the page.
        let first: Int
    }

    /// The requests.
    private let storedRequests = Mutex<[Request]>([])

    /// Each request of `messages(of:after:first:)`, the oldest first.
    var requests: [Request] { storedRequests.withLock { $0 } }

    /// Records one request.
    ///
    /// - Parameter request: The request.
    func add(_ request: Request) {
        storedRequests.withLock { $0.append(request) }
    }
}

/// A session directory that is a value type: each call goes to a backing
/// `InMemorySessionDirectory`. A test of the one endpoint of each directory
/// uses it as a directory with no identity, and a test of a server that
/// cannot fork uses it with `canFork` false.
struct ForwardingSessionDirectory: SessionDirectory {
    /// The directory that each call goes to.
    let backing: InMemorySessionDirectory

    /// True when a fork goes to the backing directory. False makes the
    /// directory a server that cannot fork: each fork throws
    /// `SessionDirectoryError.forkUnsupported`, as the default of the
    /// protocol does.
    var canFork = true

    /// Makes a read of the sessions fail, or `nil` for a directory that
    /// always reads.
    var readFailure: SessionReadFailure?

    /// The counter of the reads, or `nil`.
    var reads: SessionDirectoryReads? = nil

    /// The recorder of the changed sessions, or `nil`.
    var targets: SessionDirectoryTargets? = nil

    /// The recorder of the start requests, or `nil`.
    var startRequests: SessionDirectoryStartRequests? = nil

    /// The roots that ``unreadableRecordingRoots()`` gives.
    var unreadableRoots: [URL] = []

    /// The messages that ``inbox(of:markRead:)`` and
    /// ``messages(of:after:first:)`` give in their order, in place of the
    /// messages of the backing directory, or `nil` for the messages of the
    /// backing directory. A test sets them for messages that the backing
    /// directory cannot make: for example two messages in one millisecond
    /// whose ids sort against their delivery numbers.
    var inboxMessages: [SessionMessage]? = nil

    /// The error that ``inbox(of:markRead:)`` and
    /// ``messages(of:after:first:)`` throw, or `nil` for a read that works. A
    /// test sets it for a session that goes away between two reads of one
    /// call.
    var inboxError: SessionDirectoryError? = nil

    /// The recorder of the requests of ``messages(of:after:first:)``, or
    /// `nil`.
    var pageRequests: SessionDirectoryPageRequests? = nil

    /// The roots that the directory cannot list: ``unreadableRoots``.
    ///
    /// - Returns: The roots.
    func unreadableRecordingRoots() async -> [URL] {
        unreadableRoots
    }

    /// The summaries of the backing directory that match `query`.
    ///
    /// - Parameter query: The filter.
    /// - Returns: The summaries.
    /// - Throws: The error of ``readFailure``, else the error of the backing
    ///   directory.
    func sessions(matching query: SessionQuery) async throws -> [SessionSummary] {
        try readFailure?.throwOnce()
        reads?.add()
        return try await backing.sessions(matching: query)
    }

    /// The summary of one session of the backing directory.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The summary, or `nil`.
    /// - Throws: The error of ``readFailure``, else the error of the backing
    ///   directory.
    func summary(of id: ULID) async throws -> SessionSummary? {
        try readFailure?.throwOnce()
        reads?.add()
        return try await backing.summary(of: id)
    }

    /// Starts a session in the backing directory, and records the request in
    /// ``startRequests``.
    ///
    /// - Parameter request: The start request.
    /// - Returns: The summary of the new session.
    /// - Throws: The error of the backing directory.
    func start(_ request: SessionStartRequest) async throws -> SessionSummary {
        startRequests?.add(request)
        return try await backing.start(request)
    }

    /// Forks a session in the backing directory, when ``canFork`` is true.
    ///
    /// - Parameter request: The fork request.
    /// - Returns: The summary of the fork.
    /// - Throws: `SessionDirectoryError.forkUnsupported` when ``canFork`` is
    ///   false, else the error of the backing directory.
    func fork(_ request: SessionForkRequest) async throws -> SessionSummary {
        targets?.add(request.sourceID)
        guard canFork else {
            throw SessionDirectoryError.forkUnsupported
        }
        return try await backing.fork(request)
    }

    /// Adds tags in the backing directory.
    ///
    /// - Parameters:
    ///   - tags: The tags.
    ///   - id: The session id.
    /// - Returns: The summary with the new tags.
    /// - Throws: The error of the backing directory.
    func addTags(_ tags: Set<String>, to id: ULID) async throws -> SessionSummary {
        targets?.add(id)
        return try await backing.addTags(tags, to: id)
    }

    /// Removes tags in the backing directory.
    ///
    /// - Parameters:
    ///   - tags: The tags.
    ///   - id: The session id.
    /// - Returns: The summary with the tags that stay.
    /// - Throws: The error of the backing directory.
    func removeTags(_ tags: Set<String>, from id: ULID) async throws -> SessionSummary {
        targets?.add(id)
        return try await backing.removeTags(tags, from: id)
    }

    /// Sets a title in the backing directory.
    ///
    /// - Parameters:
    ///   - title: The title.
    ///   - id: The session id.
    /// - Returns: The summary with the new title.
    /// - Throws: The error of the backing directory.
    func setTitle(_ title: String, of id: ULID) async throws -> SessionSummary {
        targets?.add(id)
        return try await backing.setTitle(title, of: id)
    }

    /// Pins or unpins a session in the backing directory.
    ///
    /// - Parameters:
    ///   - pinned: True to pin, false to unpin.
    ///   - id: The session id.
    /// - Returns: The summary after the change.
    /// - Throws: The error of the backing directory.
    func setPinned(_ pinned: Bool, of id: ULID) async throws -> SessionSummary {
        targets?.add(id)
        return try await backing.setPinned(pinned, of: id)
    }

    /// Marks a session as used in the backing directory.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The summary with the new last-use time.
    /// - Throws: The error of the backing directory.
    func markUsed(_ id: ULID) async throws -> SessionSummary {
        try await backing.markUsed(id)
    }

    /// Sends a message through the backing directory.
    ///
    /// - Parameter message: The message.
    /// - Returns: One receipt for each target.
    /// - Throws: The error of the backing directory.
    func send(_ message: OutgoingSessionMessage) async throws -> [SessionSendReceipt] {
        try await backing.send(message)
    }

    /// The unread messages of the backing directory to `id`, or
    /// ``inboxMessages`` when a test set them.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - markRead: True to mark them read. ``inboxMessages`` stay as they
    ///     are.
    /// - Returns: The messages.
    /// - Throws: ``inboxError`` when a test set it, else the error of the
    ///   backing directory.
    func inbox(of id: ULID, markRead: Bool) async throws -> [SessionMessage] {
        if let inboxError {
            throw inboxError
        }
        if let inboxMessages {
            return inboxMessages
        }
        return try await backing.inbox(of: id, markRead: markRead)
    }

    /// One page of the messages of the backing directory to `id`, or of
    /// ``inboxMessages`` in their order when a test set them. It records the
    /// request in ``pageRequests``.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - after: The delivery number of the last message of the page before,
    ///     or `nil` for the first page.
    ///   - first: The most messages of the page.
    /// - Returns: The page.
    /// - Throws: ``inboxError`` when a test set it, else the error of the
    ///   backing directory.
    func messages(of id: ULID, after: UInt64?, first: Int) async throws -> SessionMessagePage {
        pageRequests?.add(SessionDirectoryPageRequests.Request(after: after, first: first))
        if let inboxError {
            throw inboxError
        }
        guard let inboxMessages else {
            return try await backing.messages(of: id, after: after, first: first)
        }
        let rest = inboxMessages.filter { message in after.map { message.deliveryNumber > $0 } ?? true }
        return SessionMessagePage(messages: Array(rest.prefix(first)), hasMoreMessages: rest.count > first)
    }

    /// Marks messages of the backing directory read.
    ///
    /// - Parameters:
    ///   - mark: The message, or the message and each unread message before it.
    ///   - id: The session that has the messages.
    /// - Returns: What the backing directory gives.
    /// - Throws: What the backing directory throws.
    func markRead(_ mark: SessionMessageMark, of id: ULID) async throws -> [SessionMessage] {
        try await backing.markRead(mark, of: id)
    }

    /// One message of the backing directory.
    ///
    /// - Parameters:
    ///   - id: The message id.
    ///   - recipient: The session that the message went to.
    /// - Returns: The message, or `nil`.
    /// - Throws: The error of the backing directory.
    func message(_ id: MailID, to recipient: ULID) async throws -> SessionMessage? {
        try await backing.message(id, to: recipient)
    }

    /// Moves a session to the Trash in the backing directory.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - mover: The session or the user that moves it.
    /// - Returns: The summary of the session in the Trash.
    /// - Throws: The error of the backing directory.
    func trash(_ id: ULID, by mover: SessionMessageSender) async throws -> SessionSummary {
        targets?.add(id)
        return try await backing.trash(id, by: mover)
    }

    /// Takes a session out of the Trash in the backing directory.
    ///
    /// - Parameters:
    ///   - id: The session id.
    ///   - mover: The session or the user that moves it.
    /// - Returns: The summary of the session after the call.
    /// - Throws: The error of the backing directory.
    func putBack(_ id: ULID, by mover: SessionMessageSender) async throws -> SessionSummary {
        targets?.add(id)
        return try await backing.putBack(id, by: mover)
    }

    /// Deletes sessions in the Trash of the backing directory.
    ///
    /// - Parameters:
    ///   - ids: The sessions to delete, or `nil` for each session in the
    ///     Trash.
    ///   - mover: The session or the user that empties the Trash.
    /// - Returns: The ids of the deleted sessions.
    /// - Throws: The error of the backing directory.
    func emptyTrash(_ ids: [ULID]?, by mover: SessionMessageSender) async throws -> [ULID] {
        ids?.forEach { targets?.add($0) }
        return try await backing.emptyTrash(ids, by: mover)
    }

    /// The events of the backing directory.
    ///
    /// - Returns: A new stream of the events.
    func events() -> AsyncStream<SessionDirectoryEvent> {
        backing.events()
    }
}

/// Makes the next read of a ``ForwardingSessionDirectory`` fail, one time.
final class SessionReadFailure: Sendable {
    /// The error of the failed read.
    struct ReadError: Error {}

    /// True when the next read fails.
    private let isArmed = Mutex(false)

    /// Makes the next read fail.
    func arm() {
        isArmed.withLock { $0 = true }
    }

    /// True until the read that fails.
    var isWaiting: Bool {
        isArmed.withLock { $0 }
    }

    /// Throws when the next read must fail. The reads after that succeed.
    ///
    /// - Throws: ``ReadError``.
    func throwOnce() throws {
        let fails = isArmed.withLock { armed in
            defer { armed = false }
            return armed
        }
        if fails {
            throw ReadError()
        }
    }
}
