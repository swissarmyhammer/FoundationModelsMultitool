// The one start path of a new session of an agent (session.md section 8,
// D90, D199 (e)).
//
// Each start goes through ``SessionsToolContext/start(with:by:)``: `add
// session`, the `addSession` mutation, and a send to `@<agent>` (`send
// message`, the `sendMessage` mutation), which starts the agent when no
// session has the name. ``SessionStartArguments/request(by:)`` is the only
// builder of a ``SessionStartRequest`` in this package, so each start has the
// same origin rule (D90) and the same folder, tag and title rules.
//
// The text of a call is read at the edge: ``SessionStartArguments`` holds no
// optional. Each argument that the caller can leave out is an enum with a
// case for each meaning, and `request(by:)` converts it to the shape of the
// Extras request.

import Foundation
import FoundationModelsExtras

/// The agent of a new session.
enum AgentChoice: Sendable, Equatable {
    /// The `AGENT.md` of the folder of the session, else the default agent
    /// (D71). The launcher resolves it.
    case folderDefault

    /// The agent with this id, as it is written.
    case agent(String)

    /// The agent of the text of a call.
    ///
    /// - Parameter text: The agent id of the call, with or without its `@`,
    ///   or `nil`. No text and a blank text name no agent.
    init(_ text: String?) {
        self = SessionsToolInput.agentID(text).map(Self.agent) ?? .folderDefault
    }

    /// The agent id of a ``SessionStartRequest``: `nil` for
    /// ``folderDefault``, which the launcher resolves.
    var requestAgentID: String? {
        switch self {
        case .folderDefault: nil
        case .agent(let id): id
        }
    }
}

/// The working folder of a new session.
enum StartFolder: Sendable, Equatable {
    /// The folder of the session that starts it, else the default folder of
    /// the launcher (AG-5). The launcher resolves it.
    case starter

    /// This folder.
    case path(URL)

    /// The folder of a folder that may be absent. A folder is always a
    /// directory URL, so one folder gives one request, whether its URL came
    /// from a path of a call or from the summary of a session.
    ///
    /// - Parameter folder: The folder, or `nil` for ``starter``.
    init(_ folder: URL?) {
        self = folder.map { .path(URL(fileURLWithPath: $0.path, isDirectory: true)) } ?? .starter
    }

    /// The working directory of a ``SessionStartRequest``: `nil` for
    /// ``starter``, which the launcher resolves.
    var requestWorkingDirectory: URL? {
        switch self {
        case .starter: nil
        case .path(let folder): folder
        }
    }
}

/// The title that a new session starts with.
enum SessionTitle: Sendable, Equatable {
    /// No title: the session has the name that the host gives it.
    case untitled

    /// This title.
    case titled(String)

    /// The title of the text of a call.
    ///
    /// - Parameter text: The title of the call, or `nil`. No text and a blank
    ///   text are no title.
    init(_ text: String?) {
        self = SessionsToolInput.nonBlank(text).map(Self.titled) ?? .untitled
    }

    /// The title of a ``SessionStartRequest``: `nil` for ``untitled``.
    var requestTitle: String? {
        switch self {
        case .untitled: nil
        case .titled(let title): title
        }
    }
}

/// The arguments of a start, read from the text of a call: the agent, the
/// folder, the first message, the tags and the title, and for a send to an
/// agent address the source session and the reply of the message.
struct SessionStartArguments: Sendable, Equatable {
    /// The agent of the session.
    let agent: AgentChoice

    /// The working folder of the session.
    let folder: StartFolder

    /// The first message, with no space around it and never blank.
    let message: String

    /// The tags that the session starts with, maybe none.
    let tags: Set<String>

    /// The title that the session starts with.
    let title: SessionTitle

    /// The session in which the user wrote the first message (D199 (f)).
    /// The first mail of a root start names it in its header.
    let source: SessionStartSource

    /// The message that the first message answers.
    let reply: SessionStartReply

    /// The start request of these arguments, for the session or the user
    /// that starts the session.
    ///
    /// A session starts a session of the origin `tool`, which no client
    /// opens in a tab. A user starts a session of the origin `client` on its
    /// client, which only that client opens in a tab (session.md section
    /// 11.5, D90).
    ///
    /// - Parameter starter: The session or the user that starts the session.
    /// - Returns: The request.
    func request(by starter: SessionMessageSender) -> SessionStartRequest {
        var request = SessionStartRequest(
            agentID: agent.requestAgentID,
            workingDirectory: folder.requestWorkingDirectory,
            firstMessage: message,
            tags: tags,
            title: title.requestTitle,
            parent: SessionParent(starter),
            source: source,
            reply: reply,
            origin: .tool)
        switch starter {
        case .session:
            break
        case .user(let clientID):
            request.requestedByClient = clientID
            request.origin = .client
        }
        return request
    }
}

extension SessionStartArguments {
    /// Reads the text arguments of a start: the arguments of `add session`
    /// and of the `AddSessionInput` of the `addSession` mutation. The first
    /// message of such a start has no source session and answers no message.
    ///
    /// - Parameters:
    ///   - agent: The agent id, with or without its `@`, or `nil` for the
    ///     agent of the folder.
    ///   - folder: The absolute path of the working folder, or `nil` for the
    ///     folder of the starter. `~` expands.
    ///   - message: The first message.
    ///   - tags: The tags, each with or without its `#`, or `nil` for none.
    ///   - title: The title, or `nil` for none.
    /// - Throws: ``SessionsRefusal`` for a relative `folder` and for a blank
    ///   `message`.
    init(
        agent: String?, folder: String?, message: String, tags: [String]?, title: String?
    ) throws(SessionsRefusal) {
        self.init(
            agent: AgentChoice(agent),
            folder: StartFolder(try SessionsToolInput.folder(folder, parameter: SessionsToolText.folderParameter)),
            message: try SessionsToolInput.requiredText(message, parameter: SessionsToolText.messageParameter),
            tags: SessionsToolInput.tagSet(tags),
            title: SessionTitle(title),
            source: .user,
            reply: .notAReply)
    }
}

/// The `AddSessionInput` input object of the `addSession` mutation: the text
/// of the call, as the client wrote it. ``arguments()`` reads it.
struct SessionStartInput: Codable, Sendable {
    /// The agent id, or `nil` for the agent of the folder.
    let agent: String?

    /// The working folder, or `nil` for the folder of the starter.
    let folder: String?

    /// The first message.
    let message: String

    /// The tags, or `nil` for none.
    let tags: [String]?

    /// The title, or `nil` for none.
    let title: String?

    /// The arguments of the start.
    ///
    /// - Returns: The arguments.
    /// - Throws: ``SessionsRefusal`` for a relative `folder` and for a blank
    ///   `message`.
    func arguments() throws(SessionsRefusal) -> SessionStartArguments {
        try SessionStartArguments(agent: agent, folder: folder, message: message, tags: tags, title: title)
    }
}

extension SessionsToolContext {
    /// Starts a new session of an agent: the one start path, for `add
    /// session`, the `addSession` mutation, and a send to an agent address.
    /// A start by a session gives the person a notice that the agent added
    /// the session (D78 (c)); a user's own start gives none.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the start.
    ///   - starter: The session or the user that starts the session.
    /// - Returns: The new session, and how its first message reached it.
    /// - Throws: Each error of `SessionDirectory.start(_:)`, also
    ///   `SessionDirectoryError.startRefused` for a start that the directory
    ///   refuses, for example past the nesting bound of sub-agents. A start
    ///   that fails gives no notice.
    func start(with arguments: SessionStartArguments, by starter: SessionMessageSender) async throws -> StartedSession {
        let started = try await directory.start(arguments.request(by: starter))
        noteStart(of: started.summary, by: starter)
        return started
    }

    /// Notes a new session for the person (D78 (c)): a session's start is a
    /// change of the agent, and a user's start is the person's own change,
    /// which gives no notice.
    ///
    /// - Parameters:
    ///   - started: The new session.
    ///   - starter: The session or the user that started it.
    private func noteStart(of started: SessionSummary, by starter: SessionMessageSender) {
        switch starter {
        case .session:
            sessions.noteChange(of: started, as: .added)
        case .user:
            break
        }
    }
}
