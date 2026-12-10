// The host side of the person notices of a model's change (D78 (c)): a sink
// that keeps each notice that it gets, and the context of one call of a
// session whose mount site has that sink.

import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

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
            sessionID: ULID(), runPlane: RunPlane(), sink: RecordingEventSink(), personNoticeSink: sink)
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
