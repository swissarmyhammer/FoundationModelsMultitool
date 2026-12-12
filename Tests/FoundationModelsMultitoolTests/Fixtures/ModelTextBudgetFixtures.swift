import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

// The host of the budget tests. A session of FoundationModelsRouter gives a budget
// from its context. These fixtures give a budget the same way, with a limit that
// the test writes exactly.

extension ModelTextBudget {
    /// A budget that counts one token for each UTF-16 unit, thus a test can
    /// write the exact limit.
    ///
    /// - Parameter left: The free tokens, or `nil` when they are not known.
    /// - Returns: The budget.
    static func units(_ left: Int?) -> ModelTextBudget {
        ModelTextBudget(tokensLeft: { left }, countTokens: { $0.utf16.count })
    }

    /// A budget that counts each UTF-16 unit but the quotes and the escapes of
    /// JSON. The JSON form of a JSON text then has the same count as the text,
    /// thus no escape hides a key that a count does not have.
    ///
    /// - Parameter left: The free tokens.
    /// - Returns: The budget.
    static func unitsWithoutEscapes(_ left: Int) -> ModelTextBudget {
        ModelTextBudget(tokensLeft: { left }, countTokens: countWithoutEscapes)
    }

    /// Counts a text as ``unitsWithoutEscapes(_:)`` does.
    ///
    /// - Parameter text: The text.
    /// - Returns: The count.
    static func countWithoutEscapes(_ text: String) -> Int {
        text.utf16.count { !"\"\\".utf16.contains($0) }
    }
}

/// Runs `body` as the call of a tool that a host mounts directly on a session.
///
/// - Parameters:
///   - budget: The budget of the host.
///   - workingDirectory: The working directory of the session: the root folder of its tools, or `nil` when the tools
///     have no folder.
///   - runPlane: The run plane of the session.
///   - body: The call.
/// - Returns: What `body` gives.
/// - Throws: What `body` throws.
nonisolated(nonsending) func withModelTextBudget<Result>(
    _ budget: ModelTextBudget?, workingDirectory: URL?, on runPlane: RunPlane = RunPlane(userPresence: .interactive),
    _ body: nonisolated(nonsending) () async throws -> Result
) async throws -> Result {
    let context = ToolContext(
        sessionID: ULID(), runPlane: runPlane, sink: RecordingEventSink(), tool: "test", op: "test",
        completionToken: ToolContext.makeCompletionToken(), isCancelled: { false },
        inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: nil,
        personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: workingDirectory, modelTextBudget: budget)
    return try await ToolContext.$current.withValue(context, operation: body)
}

/// Mounts a background tool as a host with a budget does, sends its call to the
/// background at once, and waits for the end of the run.
///
/// - Parameters:
///   - tool: The tool. It must declare the background.
///   - arguments: The arguments of the call.
///   - budget: The budget of the host.
///   - workingDirectory: The working directory of the session: the root folder of its tools, or `nil` when the tools
///     have no folder.
/// - Returns: The terminal event of the run, whose detail is the mail of the
///   model.
/// - Throws: When the call does not give a pending envelope, or when the run
///   does not settle.
func settledMail<Arguments>(
    of tool: some Tool<Arguments, String>, calledWith arguments: Arguments, budget: ModelTextBudget?,
    workingDirectory: URL?
) async throws -> OperationEvent {
    let runPlane = RunPlane(userPresence: .interactive)
    let site = MountSite(
        sessionID: ULID(), runPlane: runPlane, sink: RecordingEventSink(), inlineSettleGrace: 0,
        correctiveRetryCap: nil, personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: workingDirectory,
        modelTextBudget: budget)
    let mounted = try #require(
        ToolMounting.makeWrapped(tool: tool, site: site, configuration: .synchronous)
            as? any Tool<Arguments, String>)
    let pending = try await mounted.call(arguments: arguments)
    let envelope = try JSONDecoder().decode(PendingRunEnvelope.self, from: Data(pending.utf8))
    return try await TerminalDetail.settledEvent(of: envelope.completionToken, on: runPlane)
}

/// The part of a cut text before the mark of the cut.
///
/// - Parameter text: The text that the model reads.
/// - Returns: The part, or `nil` when the text has no mark.
func shownPart(of text: String) -> String? {
    guard let mark = text.range(of: "[cut: characters ") else { return nil }
    let shown = text[..<mark.lowerBound]
    return String(shown.hasSuffix("\n") ? shown.dropLast() : shown)
}
