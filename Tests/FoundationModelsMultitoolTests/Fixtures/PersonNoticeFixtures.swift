// The host side of the person notices of a model's change (D78 (c)): a sink
// that keeps each notice that it gets, and the context of one call of a
// session whose mount site has that sink; and the items and the notices of
// the cases of the tool ops (`NoticeFixtures`).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A host's receiver of the notices of a session that keeps each notice, in the order of the posts.
final class KeepingNoticeSink: PersonNoticeSink {
    /// The notices that the sink got.
    private let kept = Mutex<[PersonNotice]>([])

    /// The notices that the sink got, in the order of the posts.
    var notices: [PersonNotice] {
        kept.withLock { $0 }
    }

    /// Keeps one notice.
    ///
    /// - Parameter notice: The notice.
    func post(_ notice: PersonNotice) {
        kept.withLock { $0.append(notice) }
    }
}

extension KeepingNoticeSink {
    /// Runs `body` in the context of one call of the agent of a root session whose mount site has a new sink, as a
    /// host mounts its tools.
    ///
    /// - Parameter body: The call. It gets the sink of the session.
    /// - Returns: What `body` returned.
    /// - Throws: When the mount gives no context, and what `body` threw.
    static func withSession<Result>(_ body: (KeepingNoticeSink) async throws -> Result) async throws -> Result {
        let sink = KeepingNoticeSink()
        let site = MountSite(
            sessionID: ULID(), runPlane: RunPlane(userPresence: .interactive), sink: RecordingEventSink(),
            inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil, personNoticeSink: sink,
            // No folder: the notice tests have no session folder, and no call reads one.
            workingDirectory: nil)
        let box = CapturedContextBox()
        let mounted = try #require(
            ToolMounting.makeWrapped(tool: ContextCaptureTool(box: box), site: site, configuration: .synchronous)
                as? any Tool<CaptureArguments, String>)
        _ = try await mounted.call(arguments: CaptureArguments(note: "notice"))
        let context = try #require(box.context, "the call on the site read no context")
        return try await ToolContext.$current.withValue(context) { try await body(sink) }
    }
}

extension KeepingNoticeSink {
    /// Runs `body` in the context of one call of the agent of a root session whose mount site has a new sink, after it
    /// registers that session in `directory`, so that the operations of the `sessions` tool act for it.
    ///
    /// - Parameters:
    ///   - directory: The directory that gets the caller session.
    ///   - body: The call. It gets the sink of the session and the id of the caller session.
    /// - Returns: What `body` returned.
    /// - Throws: When the mount gives no context, and what `body` threw.
    static func withCaller<Result>(
        in directory: InMemorySessionDirectory, _ body: (KeepingNoticeSink, ULID) async throws -> Result
    ) async throws -> Result {
        try await withSession { sink in
            let callerID = try #require(ToolContext.current?.sessionID)
            directory.register(SessionsToolFixtures.summary(id: callerID))
            return try await body(sink, callerID)
        }
    }
}

/// The items and the notices of the cases of the person notices of a model's change: an MCP registry with one server
/// and a session directory with one target session, each in a start state, and the notice of each change.
enum NoticeFixtures {
    /// The time of each trash of the MCP registry: no case reads the clock of the system.
    static let trashTime = Date(timeIntervalSince1970: 1_800_000_000)

    /// The name of the MCP server of each case.
    static let serverName = "github"

    /// The name of the MCP server that a case adds.
    static let addedServerName = "linear"

    /// The name of an MCP server that the registry does not have.
    static let absentServerName = "absent"

    /// The program of the stdio servers of the cases.
    static let serverCommand = "/bin/echo"

    /// The noun of an MCP server in the text for the person.
    static let serverNoun = "MCP server"

    /// The noun of a session in the text for the person.
    static let sessionNoun = "session"

    /// The noun of the share of a session in the text for the person.
    static let shareNoun = "share of the session"

    /// The title of the target session of each sessions case.
    static let sessionTitle = "Parser review"

    /// The tag that the cases add and remove.
    static let tag = "review"

    /// The first message of a session that a case starts.
    static let firstMessage = "Go."

    /// The client of a person's own change.
    static let person = GraphQLViewer(clientId: "client-test")

    /// What an item is before the call of a case.
    enum Start: Sendable {
        /// The item is on, with no tag.
        case on

        /// The item is off.
        case off

        /// The item has the tag of the cases.
        case tagged

        /// The item is in the Trash.
        case trashed
    }

    /// Gives an MCP registry with the server of the cases in a start state.
    ///
    /// - Parameter start: The state of the server.
    /// - Returns: The registry.
    /// - Throws: An error of the trash of the server.
    static func registry(_ start: Start = .on) async throws -> MCPServerRegistry {
        let entry = MCPServerEntry(
            name: serverName, transport: .stdio(command: serverCommand, args: [], env: [:]), enabled: start != .off,
            tags: start == .tagged ? [tag] : [])
        let registry = MCPServerRegistry(storage: InMemoryMCPServerStorage([entry]), now: { trashTime })
        if start == .trashed {
            _ = try await registry.trash(named: serverName, at: trashTime)
        }
        return registry
    }

    /// Gives a directory with a launcher and the target session of the cases in a start state.
    ///
    /// - Parameter start: The state of the session.
    /// - Returns: The directory and the session.
    /// - Throws: An error of the trash of the session.
    static func sessionDirectory(
        _ start: Start = .on
    ) async throws -> (directory: InMemorySessionDirectory, target: SessionSummary) {
        let directory = SessionsToolFixtures.directoryWithLauncher()
        let target = SessionsToolFixtures.summary(tags: start == .tagged ? [tag] : [], title: sessionTitle)
        directory.register(target)
        if start == .trashed {
            _ = try await directory.trash(target.id, by: .user(clientID: person.clientId))
        }
        return (directory, target)
    }

    /// Gives the notice of a model's change of an MCP server.
    ///
    /// - Parameters:
    ///   - kind: What the model did.
    ///   - name: The name of the server. The default is the server of each case.
    /// - Returns: The notice.
    static func serverNotice(as kind: PersonNotice.Kind, name: String = serverName) -> PersonNotice {
        PersonNotice(noun: serverNoun, itemID: name, itemName: name, kind: kind)
    }

    /// Gives the notice of a model's change of a session.
    ///
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - name: The name of the session. The default is the title of the target session.
    ///   - kind: What the model did.
    /// - Returns: The notice.
    static func sessionNotice(_ id: ULID, named name: String = sessionTitle, as kind: PersonNotice.Kind) -> PersonNotice {
        PersonNotice(noun: sessionNoun, itemID: id.ulidString, itemName: name, kind: kind)
    }

    /// Gives the notice of a model's change of the share of the target session.
    ///
    /// - Parameters:
    ///   - id: The id of the session.
    ///   - kind: What the model did.
    /// - Returns: The notice.
    static func shareNotice(_ id: ULID, as kind: PersonNotice.Kind) -> PersonNotice {
        PersonNotice(noun: shareNoun, itemID: id.ulidString, itemName: sessionTitle, kind: kind)
    }
}
