// `SessionsGraphMutationTests` — the behavioral suite of the mutations of the
// `sessions` GraphQL endpoint (MT-10, task `^af25em5`).
//
// Each case runs its mutations on its own `InMemorySessionDirectory`, with a
// fixed clock, and reads the directory after the call. The parity cases run
// each tool op and its mutation on two fresh directories that hold the same
// sessions, and compare the two directories after the call. No case waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the mutations of the `sessions` GraphQL endpoint: the
/// parity of each mutation with its tool op, the sender of each viewer kind,
/// the tab rule of a start, the refusals, and the aliases.
@Suite("SessionsGraphMutationTests", .ownsTemporaryDirectories)
struct SessionsGraphMutationTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The ID of the client of the cases.
    private static let clientId = "client-test"

    /// The folder that a start names in its `cwd`.
    private static let namedFolder = URL(fileURLWithPath: "/work/other")

    /// An agent id near ``SessionsToolFixtures/agentID``, which the launcher
    /// does not know.
    private static let misspelledAgent = "codr"

    /// The first message of each start.
    private static let firstMessage = "Review the parser and report back."

    /// The text of the message that the target of a scene sends to the
    /// caller, and of each send.
    private static let messageText = "The build is green again."

    /// The text of each reply.
    private static let replyText = "Thanks, I will look at it."

    /// A tag that the target of a scene has, and that a tag case adds.
    private static let reviewTag = "review"

    /// A second tag that the target of a scene has, which an untag case
    /// removes.
    private static let keptTag = "api"

    /// The title of the rename and the start cases.
    private static let title = "Parser review"

    /// The slug of ``title``.
    private static let titleSlug = "parser-review"

    /// A text that is not a valid tag.
    private static let invalidTag = "not a tag!"

    /// A text that holds only space.
    private static let blank = "  "

    /// A text that is no id and no message address.
    private static let notAnID = "nowhere"

    /// A relative folder.
    private static let relativeFolder = "work/other"

    /// The code of the toolkit for a session or a message that the endpoint
    /// does not hold.
    private static let notFound = "NOT_FOUND"

    /// The client of the cases.
    private static let clientViewer = GraphQLViewer(clientId: clientId)

    // MARK: - Scenes

    /// The sessions and the messages of one case, staged the same way in
    /// each directory. Only the message ids differ from one directory to the
    /// other.
    struct Scene: Sendable {
        /// The caller session: the session of the agent.
        let caller: ULID

        /// An idle root session with the tags ``reviewTag`` and ``keptTag``.
        let target: ULID

        /// A session in the Trash.
        let trashed: ULID

        /// The message that ``target`` sent to ``caller``.
        let original: MailID

        /// The message that the user sent to ``caller``.
        let fromUser: MailID
    }

    /// Stages a scene in `directory`, whose caller session is registered.
    ///
    /// - Parameters:
    ///   - target: The id of the target session.
    ///   - trashed: The id of the session in the Trash.
    ///   - caller: The caller session.
    ///   - directory: The directory.
    /// - Returns: The scene.
    /// - Throws: What the directory throws, or an error when a send makes no
    ///   message.
    private static func stage(
        target: ULID, trashed: ULID, caller: ULID, in directory: InMemorySessionDirectory
    ) async throws -> Scene {
        directory.register(Fixtures.summary(id: target, tags: [reviewTag, keptTag]))
        directory.register(Fixtures.summary(id: trashed))
        _ = try await directory.trash(trashed, by: .user(clientID: clientId))
        try directory.startUserTurn(of: target)
        let original = try await deliver(
            OutgoingSessionMessage(from: .session(target), to: .session(caller), text: messageText), in: directory)
        try directory.finishTurn(of: target, lastSummary: nil)
        let fromUser = try await deliver(
            OutgoingSessionMessage(from: .user(clientID: clientId), to: .session(caller), text: messageText),
            in: directory)
        return Scene(caller: caller, target: target, trashed: trashed, original: original, fromUser: fromUser)
    }

    /// Sends one message to one session.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - directory: The directory.
    /// - Returns: The id of the message.
    /// - Throws: What the directory throws, or an error when the send made
    ///   no message.
    private static func deliver(
        _ message: OutgoingSessionMessage, in directory: InMemorySessionDirectory
    ) async throws -> MailID {
        try #require(try await directory.send(message).first?.messageID)
    }

    /// Runs `body` as the caller, after it stages one scene in each
    /// directory, with the same session ids in each.
    ///
    /// - Parameters:
    ///   - directories: The directories.
    ///   - body: The work, given the scene of each directory, in order.
    /// - Returns: What `body` returned.
    /// - Throws: What the staging or `body` throws.
    private static func inScenes<Result>(
        _ directories: [InMemorySessionDirectory], _ body: ([Scene]) async throws -> Result
    ) async throws -> Result {
        let target = ULID()
        let trashed = ULID()
        return try await withOuterRunContext { context in
            let scenes = try await directories.mappedInOrder { directory in
                directory.register(Fixtures.summary(id: context.sessionID))
                return try await stage(target: target, trashed: trashed, caller: context.sessionID, in: directory)
            }
            return try await ToolContext.$current.withValue(context) { try await body(scenes) }
        }
    }

    /// Runs one op of the `sessions` tool on `directory`.
    ///
    /// - Parameters:
    ///   - payload: The payload of the op.
    ///   - directory: The directory.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func callTool(_ payload: GeneratedContent, on directory: InMemorySessionDirectory) async throws
        -> String
    {
        try await SessionsTool(directory: directory).call(arguments: payload)
    }

    /// The facts of a directory that a change can reach, one line for each
    /// session, also each session in the Trash, sorted, with each session id that is not in `known` written
    /// as `new`, and each message id left out, so two directories compare.
    ///
    /// - Parameters:
    ///   - directory: The directory.
    ///   - known: The session ids that both directories hold.
    /// - Returns: The lines.
    /// - Throws: What the directory throws.
    private static func facts(of directory: InMemorySessionDirectory, known: Set<ULID>) async throws -> [String] {
        let name: (ULID?) -> String = { id in id.map { known.contains($0) ? $0.ulidString : "new" } ?? "none" }
        let summaries = try await directory.sessions(
            matching: SessionQuery(trashed: nil, includesRecorded: true, limit: .max))
        return try await summaries.mappedInOrder { summary in
            try await factLine(of: summary, in: directory, naming: name)
        }
        .sorted()
    }

    /// The facts of one session that a change can reach, on one line, with
    /// each session id written by `name` and each message id left out.
    ///
    /// - Parameters:
    ///   - summary: The session.
    ///   - directory: The directory, for the inbox of the session.
    ///   - name: Writes a session id, or `nil`.
    /// - Returns: The line.
    /// - Throws: What the directory throws.
    private static func factLine(
        of summary: SessionSummary, in directory: InMemorySessionDirectory, naming name: (ULID?) -> String
    ) async throws -> String {
        let inbox = try await directory.inbox(of: summary.id, markRead: false).map { message in
            let sender: String =
                switch message.from {
                case .session(let id): name(id)
                case .user(let clientID): "user \(clientID)"
                }
            return "\(sender) \(message.text) reply \(message.inReplyTo != nil) depth \(message.chainDepth)"
        }
        return "\(name(summary.id)) \(summary.agentID) \(summary.workingDirectory.path) \(summary.title ?? "-") "
            + "\(summary.tags.sorted()) \(summary.kind) \(summary.state) \(summary.origin) "
            + "parent \(name(summary.parentID)) startedBy \(name(summary.startedBy)) live \(summary.isLive) "
            + "inbox \(inbox)"
    }

    /// The `started` event of one session in a stream.
    ///
    /// - Parameters:
    ///   - id: The id of the session, as the endpoint gives it.
    ///   - events: The stream.
    /// - Returns: The summary and the requesting client of the event, or
    ///   `nil` when the stream ends with none.
    private static func start(
        of id: String?, in events: AsyncStream<SessionDirectoryEvent>
    ) async -> (summary: SessionSummary, requestedByClient: String?)? {
        for await event in events {
            if case .started(let summary, let requestedByClient) = event, summary.id.ulidString == id {
                return (summary, requestedByClient)
            }
        }
        return nil
    }

    /// The input object of a start of ``firstMessage`` by
    /// ``SessionsToolFixtures/agentID``, in GraphQL.
    private static let startInput = "{agentId: \"\(Fixtures.agentID)\", message: \"\(firstMessage)\"}"

    // MARK: - Parity of each op and its mutation

    /// One tool op and its mutation, which do the same change.
    struct ParityCase: Sendable, CustomTestStringConvertible {
        /// The op string of the tool op, with the field of the call when
        /// more than one case calls the same op.
        let op: String

        /// The payload of the tool op in a scene.
        let payload: @Sendable (Scene) -> GeneratedContent

        /// The mutation document in a scene.
        let mutation: @Sendable (Scene) -> String

        /// The name of the case in the test report.
        var testDescription: String { op }
    }

    /// The fields of an `add session` call with each parameter.
    private static var addFields: [(String, any ConvertibleToGeneratedContent)] {
        [
            ("agent", Fixtures.agentID), ("folder", namedFolder.path), ("message", firstMessage),
            ("tags", [reviewTag]), ("title", title),
        ]
    }

    /// One case for each tool op that changes the directory.
    static let parityCases: [ParityCase] = [
        ParityCase(
            op: "add session",
            payload: { _ in Fixtures.payload("add session", addFields) },
            mutation: { _ in
                "mutation { addSession(input: {agent: \"\(Fixtures.agentID)\", folder: \"\(namedFolder.path)\", "
                    + "message: \"\(firstMessage)\", tags: [\"\(reviewTag)\"], title: \"\(title)\"}) { id } }"
            }),
        ParityCase(
            op: "start session",
            payload: { _ in
                Fixtures.payload(
                    "start session",
                    [
                        ("agent", Fixtures.agentID), ("cwd", namedFolder.path), ("message", firstMessage),
                        ("tags", [reviewTag]), ("title", title),
                    ])
            },
            mutation: { _ in
                "mutation { startSession(input: {agentId: \"\(Fixtures.agentID)\", cwd: \"\(namedFolder.path)\", "
                    + "message: \"\(firstMessage)\", tags: [\"\(reviewTag)\"], title: \"\(title)\"}) { id } }"
            }),
        ParityCase(
            op: "tag session",
            payload: { scene in
                Fixtures.payload("tag session", [("id", scene.caller.ulidString), ("tags", [reviewTag])])
            },
            mutation: { scene in
                "mutation { tagSession(input: {id: \"\(scene.caller.ulidString)\", tags: [\"\(reviewTag)\"]}) { id } }"
            }),
        ParityCase(
            op: "untag session",
            payload: { scene in
                Fixtures.payload("untag session", [("id", scene.target.ulidString), ("tags", [keptTag])])
            },
            mutation: { scene in
                "mutation { untagSession(input: {id: \"\(scene.target.ulidString)\", tags: [\"\(keptTag)\"]}) { id } }"
            }),
        ParityCase(
            op: "edit session with a title",
            payload: { scene in
                Fixtures.payload("edit session", [("id", scene.target.ulidString), ("title", title)])
            },
            mutation: { scene in
                "mutation { updateSession(input: {id: \"\(scene.target.ulidString)\", title: \"\(title)\"}) { id } }"
            }),
        ParityCase(
            op: "trash session",
            payload: { scene in Fixtures.payload("trash session", [("id", scene.target.ulidString)]) },
            mutation: { scene in "mutation { trashSession(input: {id: \"\(scene.target.ulidString)\"}) { id } }" }),
        ParityCase(
            op: "restore session",
            payload: { scene in Fixtures.payload("restore session", [("id", scene.trashed.ulidString)]) },
            mutation: { scene in "mutation { restoreSession(input: {id: \"\(scene.trashed.ulidString)\"}) { id } }" }),
        ParityCase(
            op: "empty trash",
            payload: { scene in Fixtures.payload("empty trash", [("ids", [scene.trashed.ulidString])]) },
            mutation: { scene in "mutation { emptyTrash(input: {ids: [\"\(scene.trashed.ulidString)\"]}) { count } }" }),
        ParityCase(
            op: "fork session",
            payload: { scene in
                Fixtures.payload("fork session", [("id", scene.target.ulidString), ("message", firstMessage)])
            },
            mutation: { scene in
                "mutation { forkSession(input: {id: \"\(scene.target.ulidString)\", message: \"\(firstMessage)\"}) "
                    + "{ id } }"
            }),
        ParityCase(
            op: "send message",
            payload: { scene in
                Fixtures.payload("send message", [("to", scene.target.ulidString), ("message", messageText)])
            },
            mutation: { scene in
                "mutation { sendMessage(input: {to: \"\(scene.target.ulidString)\", message: \"\(messageText)\"}) "
                    + "{ outcome } }"
            }),
        ParityCase(
            op: "reply message",
            payload: { scene in
                Fixtures.payload("reply message", [("inReplyTo", "\(scene.original)"), ("message", replyText)])
            },
            mutation: { scene in
                "mutation { replyMessage(input: {sessionId: \"\(scene.caller.ulidString)\", "
                    + "inReplyTo: \"\(scene.original)\", message: \"\(replyText)\"}) { outcome } }"
            }),
    ]

    /// The tool op and its mutation, called by the agent, change two fresh
    /// directories that hold the same sessions the same way.
    @Test("each mutation changes the directory as its tool op does", arguments: parityCases)
    func eachMutationChangesTheDirectoryAsItsOpDoes(_ parity: ParityCase) async throws {
        let byTool = Fixtures.directoryWithLauncher()
        let byGraph = Fixtures.directoryWithLauncher()

        let (reply, staged, known) = try await Self.inScenes([byTool, byGraph]) { scenes in
            let known: Set<ULID> = [scenes[0].caller, scenes[0].target, scenes[0].trashed]
            let staged = try await Self.facts(of: byTool, known: known)
            _ = try await Self.callTool(parity.payload(scenes[0]), on: byTool)
            let reply = try await GraphQLReply.run(parity.mutation(scenes[1]), on: SessionsGraph.endpoint(of: byGraph))
            return (reply, staged, known)
        }
        let changedByTool = try await Self.facts(of: byTool, known: known)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(changedByTool != staged)
        #expect(try await Self.facts(of: byGraph, known: known) == changedByTool)
    }

    // MARK: - Refusals

    /// One call that the tool op and its mutation refuse with the same text.
    struct RefusalCase: Sendable, CustomTestStringConvertible {
        /// The code that the endpoint gives.
        let code: String

        /// What the call does wrong.
        let fault: String

        /// The payload of the tool op in a scene.
        let payload: @Sendable (Scene) -> GeneratedContent

        /// The mutation document in a scene.
        let mutation: @Sendable (Scene) -> String

        /// The name of the case in the test report.
        var testDescription: String { "\(code): \(fault)" }
    }

    /// One case for each refusal that the tool and the endpoint share.
    static let refusalCases: [RefusalCase] = [
        RefusalCase(
            code: "INVALID_SESSION", fault: "a rename to a blank title",
            payload: { scene in
                Fixtures.payload("edit session", [("id", scene.target.ulidString), ("title", blank)])
            },
            mutation: { scene in
                "mutation { updateSession(input: {id: \"\(scene.target.ulidString)\", title: \"\(blank)\"}) { id } }"
            }),
        RefusalCase(
            code: "INVALID_SESSION", fault: "a tag that is not valid",
            payload: { scene in
                Fixtures.payload("tag session", [("id", scene.target.ulidString), ("tags", [invalidTag])])
            },
            mutation: { scene in
                "mutation { tagSession(input: {id: \"\(scene.target.ulidString)\", tags: [\"\(invalidTag)\"]}) { id } }"
            }),
        RefusalCase(
            code: "INVALID_SESSION", fault: "a tag call with no tag",
            payload: { scene in Fixtures.payload("tag session", [("id", scene.target.ulidString), ("tags", [blank])]) },
            mutation: { scene in
                "mutation { tagSession(input: {id: \"\(scene.target.ulidString)\", tags: [\"\(blank)\"]}) { id } }"
            }),
        RefusalCase(
            code: "NOT_FOUND", fault: "an id that is not a session id",
            payload: { _ in Fixtures.payload("tag session", [("id", notAnID), ("tags", [reviewTag])]) },
            mutation: { _ in "mutation { tagSession(input: {id: \"\(notAnID)\", tags: [\"\(reviewTag)\"]}) { id } }" }),
        RefusalCase(
            code: "INVALID_ADDRESS", fault: "an address in no form",
            payload: { _ in Fixtures.payload("send message", [("to", notAnID), ("message", messageText)]) },
            mutation: { _ in
                "mutation { sendMessage(input: {to: \"\(notAnID)\", message: \"\(messageText)\"}) { outcome } }"
            }),
        RefusalCase(
            code: "UNKNOWN_AGENT", fault: "an add of a session of an agent that the launcher does not know",
            payload: { _ in Fixtures.payload("add session", [("agent", misspelledAgent), ("message", firstMessage)]) },
            mutation: { _ in
                "mutation { addSession(input: {agent: \"\(misspelledAgent)\", message: \"\(firstMessage)\"}) { id } }"
            }),
        RefusalCase(
            code: "UNKNOWN_AGENT", fault: "a start of an agent that the launcher does not know",
            payload: { _ in
                Fixtures.payload("start session", [("agent", misspelledAgent), ("message", firstMessage)])
            },
            mutation: { _ in
                "mutation { startSession(input: {agentId: \"\(misspelledAgent)\", message: \"\(firstMessage)\"}) "
                    + "{ id } }"
            }),
        RefusalCase(
            code: "INVALID_SESSION", fault: "a start in a relative folder",
            payload: { _ in Fixtures.payload("start session", [("cwd", relativeFolder), ("message", firstMessage)]) },
            mutation: { _ in
                "mutation { startSession(input: {cwd: \"\(relativeFolder)\", message: \"\(firstMessage)\"}) { id } }"
            }),
        RefusalCase(
            code: "TRASHED_SESSION", fault: "a trash of a session in the Trash",
            payload: { scene in Fixtures.payload("trash session", [("id", scene.trashed.ulidString)]) },
            mutation: { scene in "mutation { trashSession(input: {id: \"\(scene.trashed.ulidString)\"}) { id } }" }),
        RefusalCase(
            code: "TRASHED_SESSION", fault: "a fork of a session in the Trash",
            payload: { scene in Fixtures.payload("fork session", [("id", scene.trashed.ulidString)]) },
            mutation: { scene in "mutation { forkSession(input: {id: \"\(scene.trashed.ulidString)\"}) { id } }" }),
        RefusalCase(
            code: "NOT_IN_TRASH", fault: "a restore of a session that is not in the Trash",
            payload: { scene in Fixtures.payload("restore session", [("id", scene.target.ulidString)]) },
            mutation: { scene in "mutation { restoreSession(input: {id: \"\(scene.target.ulidString)\"}) { id } }" }),
        RefusalCase(
            code: "NOT_IN_TRASH", fault: "an empty of the Trash with a session that is not in the Trash",
            payload: { scene in Fixtures.payload("empty trash", [("ids", [scene.target.ulidString])]) },
            mutation: { scene in
                "mutation { emptyTrash(input: {ids: [\"\(scene.target.ulidString)\"]}) { count } }"
            }),
        RefusalCase(
            code: "USER_MESSAGE", fault: "a reply to a message from the user",
            payload: { scene in
                Fixtures.payload("reply message", [("inReplyTo", "\(scene.fromUser)"), ("message", replyText)])
            },
            mutation: { scene in
                "mutation { replyMessage(input: {sessionId: \"\(scene.caller.ulidString)\", "
                    + "inReplyTo: \"\(scene.fromUser)\", message: \"\(replyText)\"}) { outcome } }"
            }),
        RefusalCase(
            code: "INVALID_MESSAGE_ID", fault: "a reply to a text that is not a message id",
            payload: { _ in Fixtures.payload("reply message", [("inReplyTo", notAnID), ("message", replyText)]) },
            mutation: { scene in
                "mutation { replyMessage(input: {sessionId: \"\(scene.caller.ulidString)\", inReplyTo: \"\(notAnID)\", "
                    + "message: \"\(replyText)\"}) { outcome } }"
            }),
        RefusalCase(
            code: "SHARING_UNAVAILABLE", fault: "a share on a server with no sharer",
            payload: { scene in Fixtures.payload("add share", [("id", scene.target.ulidString)]) },
            mutation: { scene in "mutation { addShare(input: {id: \"\(scene.target.ulidString)\"}) { id } }" }),
        RefusalCase(
            code: "SHARING_UNAVAILABLE", fault: "an update of a share on a server with no sharer",
            payload: { scene in Fixtures.payload("edit share", [("id", scene.target.ulidString)]) },
            mutation: { scene in
                "mutation { updateShare(input: {id: \"\(scene.target.ulidString)\"}) { id } }"
            }),
        RefusalCase(
            code: "SHARING_UNAVAILABLE", fault: "a stop of a share on a server with no sharer",
            payload: { scene in Fixtures.payload("remove share", [("id", scene.target.ulidString)]) },
            mutation: { scene in
                "mutation { removeShare(input: {id: \"\(scene.target.ulidString)\"}) { id } }"
            }),
    ]

    /// The mutation refuses what the tool op refuses, with the corrective of
    /// the tool as the message of its coded error, and changes nothing.
    @Test("each mutation refuses with the corrective of its tool op", arguments: refusalCases)
    func eachMutationRefusesWithTheCorrectiveOfItsOp(_ refusal: RefusalCase) async throws {
        let directory = Fixtures.directoryWithLauncher()

        let (answer, reply, staged, known) = try await Self.inScenes([directory]) { scenes in
            let known: Set<ULID> = [scenes[0].caller, scenes[0].target, scenes[0].trashed]
            let staged = try await Self.facts(of: directory, known: known)
            let answer = try await Self.callTool(refusal.payload(scenes[0]), on: directory)
            let reply = try await GraphQLReply.run(
                refusal.mutation(scenes[0]), on: SessionsGraph.endpoint(of: directory))
            return (answer, reply, staged, known)
        }

        #expect(reply.codes == [refusal.code])
        #expect(reply.toolAnswers == [answer])
        #expect(try await Self.facts(of: directory, known: known) == staged)
    }

    /// The agent, a call with no viewer, acts as its own session, so a call
    /// with no caller session gets `MISSING_CALLER` with the corrective of
    /// the tool, and starts nothing.
    @Test("a start by the agent with no caller session gives MISSING_CALLER with the corrective of the tool")
    func aStartWithNoCallerGivesMissingCaller() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let answer = try await Self.callTool(
            Fixtures.payload("start session", [("message", Self.firstMessage)]), on: directory)
        let reply = try await GraphQLReply.run(
            "mutation { startSession(input: \(Self.startInput)) { id } }", on: SessionsGraph.endpoint(of: directory))

        #expect(reply.codes == ["MISSING_CALLER"])
        #expect(reply.messages == [answer])
        #expect(try await directory.sessions(matching: SessionQuery(includesRecorded: true)).isEmpty)
    }

    /// A mutation by the agent on an id that no session has gives the
    /// `NOT_FOUND` of the toolkit.
    @Test("a mutation on an unknown session gives NOT_FOUND")
    func anUnknownSessionGivesNotFound() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let reply = try await Self.inScenes([directory]) { _ in
            try await GraphQLReply.run(
                "mutation { updateSession(input: {id: \"\(ULID().ulidString)\", title: \"\(Self.title)\"}) { id } }",
                on: SessionsGraph.endpoint(of: directory))
        }

        #expect(reply.codes == [Self.notFound])
    }

    // MARK: - Restore

    /// The state that the endpoint gives for a session that is idle.
    private static let idleState = "IDLE"

    /// The `restoreSession` mutation of one session, with the state of the
    /// session after the call.
    ///
    /// - Parameter id: The session.
    /// - Returns: The mutation document.
    private static func restoreMutation(of id: ULID) -> String {
        "mutation { restoreSession(input: {id: \"\(id.ulidString)\"}) { id state } }"
    }

    /// `restoreSession` gives the session, which is idle after the call.
    @Test("restoreSession gives the session with the state IDLE")
    func restoreSessionGivesTheIdleSession() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let reply = try await Self.inScenes([directory]) { scenes in
            try await GraphQLReply.run(
                Self.restoreMutation(of: scenes[0].trashed), viewer: Self.clientViewer,
                on: SessionsGraph.endpoint(of: directory))
        }

        #expect(try reply.object("restoreSession")["state"] as? String == Self.idleState)
    }

    /// A second `restoreSession` of the same session gives the coded error
    /// `NOT_IN_TRASH`: it is not silent, so a client knows the state.
    @Test("a second restoreSession of a session gives NOT_IN_TRASH")
    func aSecondRestoreGivesNotInTrash() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let reply = try await Self.inScenes([directory]) { scenes in
            let mutation = Self.restoreMutation(of: scenes[0].trashed)
            _ = try await GraphQLReply.run(
                mutation, viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))
            return try await GraphQLReply.run(
                mutation, viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))
        }

        #expect(reply.codes == ["NOT_IN_TRASH"])
    }

    /// `updateSession` has no input field `archived`: the Trash is the
    /// mutations `trashSession` and `restoreSession`.
    @Test("updateSession with archived is an error, and changes nothing")
    func updateSessionHasNoArchived() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let (reply, state) = try await Self.inScenes([directory]) { scenes in
            let reply = try await GraphQLReply.run(
                "mutation { updateSession(input: {id: \"\(scenes[0].target.ulidString)\", archived: true}) { id } }",
                viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))
            return (reply, try await Fixtures.summary(of: scenes[0].target, in: directory).state)
        }

        #expect(!reply.codes.isEmpty)
        #expect(state != .trashed)
    }

    // MARK: - Who acts

    /// A start from a client is a start of the user on that
    /// client: the origin is `CLIENT`, no session started it, and the
    /// `started` event names that client, so only that client opens a tab
    /// (D90).
    @Test("a start from a client opens a tab only for that client")
    func aClientStartOpensATabOnlyForThatClient() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let events = directory.events()

        let reply = try await GraphQLReply.run(
            "mutation { startSession(input: \(Self.startInput)) { id origin startedBy { id } } }",
            viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))
        directory.finishEventStreams()
        let session = try reply.object("startSession")
        let started = try #require(await Self.start(of: session["id"] as? String, in: events))

        #expect(session["origin"] as? String == "CLIENT")
        #expect(session["startedBy"] is NSNull)
        #expect(started.requestedByClient == Self.clientId)
        #expect(started.summary.workingDirectory.path == Fixtures.launcherFolder.path)
    }

    /// A start by the agent is a start of a model: the origin is `TOOL`, the
    /// caller started it, and the `started` event names no client, so no
    /// client opens a tab (D90).
    @Test("a start by the agent opens no tab")
    func anAgentStartOpensNoTab() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let events = directory.events()

        let (reply, callerID) = try await Fixtures.asCaller(in: directory) { callerID in
            let document = "mutation { startSession(input: \(Self.startInput)) { id origin } }"
            return (try await GraphQLReply.run(document, on: SessionsGraph.endpoint(of: directory)), callerID)
        }
        directory.finishEventStreams()
        let session = try reply.object("startSession")
        let started = try #require(await Self.start(of: session["id"] as? String, in: events))

        #expect(session["origin"] as? String == "TOOL")
        #expect(started.summary.startedBy == callerID)
        #expect(started.requestedByClient == nil)
    }

    /// A send from a client is input of the user: the target gets
    /// the message from the user on that client, at depth 1.
    @Test("a send from a client comes from the user on that client")
    func aClientSendComesFromTheUser() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        directory.register(target)

        let reply = try await GraphQLReply.run(
            "mutation { sendMessage(input: {to: \"\(target.id.ulidString)\", message: \"\(Self.messageText)\"}) "
                + "{ outcome target { id } } }", viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))
        let inbox = try await directory.inbox(of: target.id, markRead: false)

        let receipts = try reply.list("sendMessage")
        #expect(receipts.map { $0["outcome"] as? String } == ["DELIVERED"])
        #expect(receipts.map { ($0["target"] as? [String: Any])?["id"] as? String } == [target.id.ulidString])
        #expect(inbox.map(\.from) == [.user(clientID: Self.clientId)])
        #expect(inbox.map(\.text) == [Self.messageText])
    }

    /// A reply from a client answers a message that a session got:
    /// the reply goes to the sender of that message, from the user, with
    /// the id of the message that it answers.
    @Test("a reply from a client goes to the sender of the message, from the user")
    func aClientReplyGoesToTheSender() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let sender = Fixtures.summary()
        let recipient = Fixtures.summary()
        directory.register(sender)
        directory.register(recipient)
        try directory.startUserTurn(of: sender.id)
        let original = try await Self.deliver(
            OutgoingSessionMessage(from: .session(sender.id), to: .session(recipient.id), text: Self.messageText),
            in: directory)
        try directory.finishTurn(of: sender.id, lastSummary: nil)

        let reply = try await GraphQLReply.run(
            "mutation { replyMessage(input: {sessionId: \"\(recipient.id.ulidString)\", inReplyTo: \"\(original)\", "
                + "message: \"\(Self.replyText)\"}) { outcome } }", viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))
        let inbox = try await directory.inbox(of: sender.id, markRead: false)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(inbox.map(\.from) == [.user(clientID: Self.clientId)])
        #expect(inbox.map(\.inReplyTo) == [original])
        #expect(inbox.map(\.text) == [Self.replyText])
    }

    /// A mutation reads its `id` as its tool op reads it (D200 (e)): a short
    /// id names the session.
    @Test("updateSession with a short id renames that session, as edit session does")
    func updateSessionTakesAShortID() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary(folder: Self.namedFolder)
        directory.register(target)

        let reply = try await GraphQLReply.run(
            "mutation { updateSession(input: {id: \"\(target.shortID)\", title: \"\(Self.title)\"}) { title } }",
            viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))

        #expect(try reply.object("updateSession")["title"] as? String == Self.title)
    }

    /// A message to a session in the Trash gives the receipt note `trashed`
    /// of the directory (D204).
    @Test("sendMessage to a session in the Trash gives the reason trashed")
    func aSendToATrashedSessionGivesTheReasonTrashed() async throws {
        let directory = InMemorySessionDirectory()
        let trashed = Fixtures.summary()
        directory.register(trashed)
        _ = try await directory.trash(trashed.id, by: .user(clientID: Self.clientId))

        let reply = try await GraphQLReply.run(
            "mutation { sendMessage(input: {to: \"\(trashed.id.ulidString)\", message: \"\(Self.messageText)\"}) "
                + "{ reason } }", viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))

        #expect(try reply.list("sendMessage").map { $0["reason"] as? String } == ["trashed"])
    }

    // MARK: - The references of a session (D199)

    /// `sendMessage` to `@<slug>` reaches the session that `send message` of
    /// the tool reaches: the session with the slug in the folder of the
    /// caller, and not the session with the same slug in an other folder.
    @Test("sendMessage to @<slug> gives the same answer as send message of the tool")
    func aSendToASlugGivesTheAnswerOfTheTool() async throws {
        let byTool = Fixtures.directoryWithLauncher()
        let byGraph = Fixtures.directoryWithLauncher()
        let local = ULID()
        let elsewhere = ULID()
        for directory in [byTool, byGraph] {
            directory.register(Fixtures.summary(id: local, title: Self.title))
            directory.register(Fixtures.summary(id: elsewhere, title: Self.title, folder: Self.namedFolder))
        }
        let to = "@\(Self.titleSlug)"

        let (reply, known) = try await Self.inScenes([byTool, byGraph]) { scenes in
            let known: Set<ULID> = [scenes[0].caller, scenes[0].target, scenes[0].trashed, local, elsewhere]
            _ = try await Self.callTool(
                Fixtures.payload("send message", [("to", to), ("message", Self.messageText)]), on: byTool)
            let reply = try await GraphQLReply.run(
                "mutation { sendMessage(input: {to: \"\(to)\", message: \"\(Self.messageText)\"}) "
                    + "{ outcome target { id } } }", on: SessionsGraph.endpoint(of: byGraph))
            return (reply, known)
        }

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(
            try reply.list("sendMessage").map { ($0["target"] as? [String: Any])?["id"] as? String }
                == [local.ulidString])
        #expect(try await Self.facts(of: byGraph, known: known) == Self.facts(of: byTool, known: known))
    }

    // MARK: - The removed address forms (D199 (e))

    /// The name of the agent and of the slug of the `@agent:/path` case.
    private static let travelName = "travel"

    /// The folder of the `@agent:/path` case.
    private static let tripsFolder = URL(fileURLWithPath: "/work/trips")

    /// One address in a form that is not a message address: `@agent:/path`,
    /// or a folder path alone.
    struct RemovedAddressCase: Sendable, CustomTestStringConvertible {
        /// The address, as the call writes it.
        let address: String

        /// The code of the refusal of the address.
        let code: String

        /// Registers the session that the old form named in a directory.
        let stage: @Sendable (InMemorySessionDirectory) -> Void

        /// The name of the case in the test report.
        var testDescription: String { address }
    }

    /// One case for each removed form: `@agent:/path` names no session and
    /// no agent, and a folder path alone is in no form.
    static let removedAddressCases: [RemovedAddressCase] = [
        RemovedAddressCase(address: "@\(travelName):\(tripsFolder.path)", code: "UNKNOWN_AGENT") { directory in
            directory.register(Fixtures.summary(title: travelName, folder: tripsFolder))
        },
        RemovedAddressCase(address: namedFolder.path, code: "INVALID_ADDRESS") { directory in
            directory.register(Fixtures.summary(folder: namedFolder))
        },
    ]

    /// `sendMessage` to an address in a removed form gives the refusal that
    /// the tool gives as its corrective, and sends nothing.
    @Test("sendMessage to a removed address form gives the refusal and sends nothing", arguments: removedAddressCases)
    func aSendToARemovedAddressFormIsRefused(_ addressCase: RemovedAddressCase) async throws {
        let directory = Fixtures.directoryWithLauncher(agentIDs: [Self.travelName])
        addressCase.stage(directory)
        let staged = try await Self.facts(of: directory, known: [])

        let reply = try await GraphQLReply.run(
            "mutation { sendMessage(input: {to: \"\(addressCase.address)\", message: \"\(Self.messageText)\"}) "
                + "{ outcome } }", viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))

        #expect(reply.codes == [addressCase.code], "errors: \(reply.messages)")
        #expect(try await Self.facts(of: directory, known: []) == staged)
    }

    // MARK: - The source session of a send (D199 (f))

    /// The title of the target of the source session cases.
    private static let fixTitle = "Fix the API tests"

    /// The slug of ``fixTitle``.
    private static let fixSlug = "fix-the-api-tests"

    /// The code of a session caller whose `fromSession` is an other session.
    private static let sourceNotCaller = "SOURCE_NOT_CALLER"

    /// The document of a send to `@<fixSlug>` from a source session.
    ///
    /// - Parameters:
    ///   - source: The source session.
    ///   - field: The name of the field of the source session.
    /// - Returns: The document.
    private static func sourceSendDocument(from source: ULID, field: String = "fromSession") -> String {
        "mutation { sendMessage(input: {to: \"@\(fixSlug)\", message: \"\(messageText)\", "
            + "\(field): \"\(source.ulidString)\"}) { outcome target { id } } }"
    }

    /// A send from a client with `fromSession` gives a receipt, and the
    /// message in the directory has that session as its source session.
    @Test("sendMessage with fromSession records the source session of the message")
    func aSendWithASourceSessionRecordsIt() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let source = Fixtures.summary()
        let target = Fixtures.summary(title: Self.fixTitle)
        directory.register(source)
        directory.register(target)

        let reply = try await GraphQLReply.run(
            Self.sourceSendDocument(from: source.id), viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))
        let inbox = try await directory.inbox(of: target.id, markRead: false)

        #expect(try reply.list("sendMessage").map { $0["outcome"] as? String } == ["DELIVERED"])
        #expect(inbox.map(\.sourceSession) == [source.id])
    }

    /// The slug of the address resolves in the working folder of the source
    /// session first: of two sessions with the same slug, the session in
    /// that folder gets the message.
    @Test("the slug of a send with fromSession resolves in the folder of the source session first")
    func aSlugResolvesInTheFolderOfTheSourceSession() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let source = Fixtures.summary(folder: Self.namedFolder)
        let local = Fixtures.summary(title: Self.fixTitle, folder: Self.namedFolder)
        directory.register(source)
        directory.register(Fixtures.summary(title: Self.fixTitle))
        directory.register(local)

        let reply = try await GraphQLReply.run(
            Self.sourceSendDocument(from: source.id), viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(
            try reply.list("sendMessage").map { ($0["target"] as? [String: Any])?["id"] as? String }
                == [local.id.ulidString])
    }

    /// A call of the agent sends from its caller session: a `fromSession`
    /// that names an other session is refused, and no message goes.
    @Test("a session caller with a fromSession of an other session is refused")
    func aSessionCallerWithAnOtherSourceIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let (reply, staged, facts) = try await Self.inScenes([directory]) { scenes in
            let known: Set<ULID> = [scenes[0].caller, scenes[0].target, scenes[0].trashed]
            let staged = try await Self.facts(of: directory, known: known)
            let reply = try await GraphQLReply.run(
                Self.sourceSendDocument(from: scenes[0].target), on: SessionsGraph.endpoint(of: directory))
            return (reply, staged, try await Self.facts(of: directory, known: known))
        }

        #expect(reply.codes == [Self.sourceNotCaller])
        #expect(facts == staged)
    }

    /// A call of the agent whose `fromSession` is its caller session sends
    /// the message as the caller session.
    @Test("a session caller with its own session as fromSession sends")
    func aSessionCallerWithItsOwnSourceSends() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary(title: Self.fixTitle)
        directory.register(target)

        let (reply, caller) = try await Self.inScenes([directory]) { scenes in
            (
                try await GraphQLReply.run(
                    Self.sourceSendDocument(from: scenes[0].caller), on: SessionsGraph.endpoint(of: directory)),
                scenes[0].caller
            )
        }
        let inbox = try await directory.inbox(of: target.id, markRead: false)

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(inbox.map(\.from) == [.session(caller)])
    }

    /// Each alias of `fromSession` names the field, and the response tells
    /// the rewrite in `extensions.rewrites`.
    @Test(
        "each alias of fromSession works and shows in extensions.rewrites",
        arguments: ["fromSessionId", "from_session"])
    func eachAliasOfTheSourceSessionWorks(_ alias: String) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let source = Fixtures.summary()
        let target = Fixtures.summary(title: Self.fixTitle)
        directory.register(source)
        directory.register(target)

        let reply = try await GraphQLReply.run(
            Self.sourceSendDocument(from: source.id, field: alias), viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))
        let inbox = try await directory.inbox(of: target.id, markRead: false)

        #expect(reply.rewrote(alias, to: "fromSession"))
        #expect(inbox.map(\.sourceSession) == [source.id])
    }

    // MARK: - Aliases

    /// One bare verb of session.md section 14 and the mutation it names.
    struct AliasCase: Sendable, CustomTestStringConvertible {
        /// The bare verb.
        let verb: String

        /// The mutation of the schema.
        let mutation: String

        /// The input object of the call in a scene, in GraphQL.
        let input: @Sendable (Scene) -> String

        /// The selection of the call.
        let selection: String

        /// The name of the case in the test report.
        var testDescription: String { "\(verb) → \(mutation)" }
    }

    /// One case for each bare verb.
    static let aliasCases: [AliasCase] = [
        AliasCase(verb: "add", mutation: "addSession", input: { _ in startInput }, selection: "id"),
        AliasCase(verb: "createSession", mutation: "addSession", input: { _ in startInput }, selection: "id"),
        AliasCase(verb: "start", mutation: "startSession", input: { _ in startInput }, selection: "id"),
        AliasCase(
            verb: "tag", mutation: "tagSession",
            input: { scene in "{id: \"\(scene.caller.ulidString)\", tags: [\"\(reviewTag)\"]}" }, selection: "id"),
        AliasCase(
            verb: "untag", mutation: "untagSession",
            input: { scene in "{id: \"\(scene.target.ulidString)\", tags: [\"\(keptTag)\"]}" }, selection: "id"),
        AliasCase(
            verb: "editSession", mutation: "updateSession",
            input: { scene in "{id: \"\(scene.target.ulidString)\", name: \"\(title)\"}" }, selection: "id"),
        AliasCase(
            verb: "rename", mutation: "updateSession",
            input: { scene in "{id: \"\(scene.target.ulidString)\", title: \"\(title)\"}" }, selection: "id"),
        AliasCase(
            verb: "renameSession", mutation: "updateSession",
            input: { scene in "{id: \"\(scene.target.ulidString)\", title: \"\(title)\"}" }, selection: "id"),
        AliasCase(
            verb: "deleteSession", mutation: "trashSession",
            input: { scene in "{id: \"\(scene.target.ulidString)\"}" }, selection: "id"),
        AliasCase(
            verb: "removeSession", mutation: "trashSession",
            input: { scene in "{id: \"\(scene.target.ulidString)\"}" }, selection: "id"),
        AliasCase(
            verb: "trash", mutation: "trashSession", input: { scene in "{id: \"\(scene.target.ulidString)\"}" },
            selection: "id"),
        AliasCase(
            verb: "untrashSession", mutation: "restoreSession",
            input: { scene in "{id: \"\(scene.trashed.ulidString)\"}" }, selection: "id"),
        AliasCase(
            verb: "fork", mutation: "forkSession", input: { scene in "{id: \"\(scene.target.ulidString)\"}" },
            selection: "id"),
        AliasCase(
            verb: "send", mutation: "sendMessage",
            input: { scene in "{to: \"\(scene.target.ulidString)\", message: \"\(messageText)\"}" },
            selection: "outcome"),
        AliasCase(
            verb: "reply", mutation: "replyMessage",
            input: { scene in
                "{sessionId: \"\(scene.caller.ulidString)\", inReplyTo: \"\(scene.original)\", "
                    + "message: \"\(replyText)\"}"
            },
            selection: "outcome"),
    ]

    /// Each bare verb names its mutation, and the response tells the rewrite
    /// in `extensions.rewrites`.
    @Test("each bare verb works and shows in extensions.rewrites", arguments: aliasCases)
    func eachBareVerbWorks(_ alias: AliasCase) async throws {
        let directory = Fixtures.directoryWithLauncher()

        let reply = try await Self.inScenes([directory]) { scenes in
            try await GraphQLReply.run(
                "mutation { \(alias.verb)(input: \(alias.input(scenes[0]))) { \(alias.selection) } }",
                on: SessionsGraph.endpoint(of: directory))
        }

        #expect(reply.codes.isEmpty, "errors: \(reply.messages)")
        #expect(reply.data?[alias.verb] != nil)
        #expect(reply.rewrote(alias.verb, to: alias.mutation))
    }

    /// The input of a start takes the names of the arguments of the tool op:
    /// `agent`, `folder` and `prompt`.
    @Test("the input of startSession takes the aliases of the tool op")
    func theStartInputTakesTheAliasesOfTheOp() async throws {
        let directory = Fixtures.directoryWithLauncher()

        let reply = try await GraphQLReply.run(
            "mutation { startSession(input: {agent: \"\(Fixtures.agentID)\", folder: \"\(Self.namedFolder.path)\", "
                + "prompt: \"\(Self.firstMessage)\"}) { agentId cwd } }", viewer: Self.clientViewer,
            on: SessionsGraph.endpoint(of: directory))

        let session = try reply.object("startSession")
        #expect(session["agentId"] as? String == Fixtures.agentID)
        #expect(session["cwd"] as? String == Self.namedFolder.path)
        #expect(reply.rewrote("agent", to: "agentId"))
        #expect(reply.rewrote("folder", to: "cwd"))
        #expect(reply.rewrote("prompt", to: "message"))
    }

    /// `startSession` keeps its own input type, so a document that names the
    /// type in a variable still works, and it gives what `addSession` gives.
    @Test("an old startSession document with a variable of its input type still works")
    func anOldStartDocumentStillWorks() async throws {
        let variables = ["agentId": Fixtures.agentID, "cwd": Self.namedFolder.path, "message": Self.firstMessage]

        let reply = try await GraphQLReply.run(
            "mutation Start($input: StartSessionInput!) { startSession(input: $input) { agentId cwd origin } }",
            variables: ["input": .dictionary(.init(uniqueKeysWithValues: variables.map { ($0, .string($1)) }))],
            viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: Fixtures.directoryWithLauncher()))
        let added = try await GraphQLReply.run(
            "mutation Add($input: AddSessionInput!) { addSession(input: $input) { agentId cwd origin } }",
            variables: [
                "input": [
                    "agent": .string(Fixtures.agentID), "folder": .string(Self.namedFolder.path),
                    "message": .string(Self.firstMessage),
                ]
            ],
            viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: Fixtures.directoryWithLauncher()))

        let session = try reply.object("startSession")
        #expect(session["agentId"] as? String == Fixtures.agentID)
        #expect(session["cwd"] as? String == Self.namedFolder.path)
        #expect(session["origin"] as? String == "CLIENT")
        #expect(try added.object("addSession") as? [String: String] == session as? [String: String])
        #expect(reply.rewrites.isEmpty && added.rewrites.isEmpty)
    }

    /// The input of a send takes the names of the arguments of the tool op:
    /// `address` and `text`.
    @Test("the input of sendMessage takes the aliases of the tool op")
    func theSendInputTakesTheAliasesOfTheOp() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let target = Fixtures.summary()
        directory.register(target)

        let reply = try await GraphQLReply.run(
            "mutation { sendMessage(input: {address: \"\(target.id.ulidString)\", text: \"\(Self.messageText)\"}) "
                + "{ outcome } }", viewer: Self.clientViewer, on: SessionsGraph.endpoint(of: directory))

        #expect(try reply.list("sendMessage").map { $0["outcome"] as? String } == ["DELIVERED"])
        #expect(reply.rewrote("address", to: "to"))
        #expect(reply.rewrote("text", to: "message"))
    }
}
