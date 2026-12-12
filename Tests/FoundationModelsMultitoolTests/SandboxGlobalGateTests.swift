// `SandboxGlobalGateTests` — the sandbox globals pass the check of the host
// before each call, as each `tools.*` call does (card ^cw9cwjp).
//
// - `status()` shows the runs of the session: `read`.
// - `cancel()` shows a run and stops it. A run can be a program, a call of an
//   MCP server or another agent: `read`, `change`, `network`, `delegate`.
// - `notify()` and `progress()` reach the person: `send`.
// - `fullText()` shows the text of an earlier result: `read`.
//
// Each case runs a snippet with the check of a recorder or of a deny rule of a
// person (`PersonRule`). No case waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the check of the host before each call of a sandbox global.
@Suite("SandboxGlobalGateTests", .ownsTemporaryDirectories)
struct SandboxGlobalGateTests {
    /// The text of a notice of a case.
    private static let notice = "a notice of the gate test"

    /// The budget that cuts the long result of a case.
    private static let budget = 300

    /// The length of the long result of a case.
    private static let longLength = 900

    /// The calls that the check saw. The check allows each call.
    private final class Recorder: Sendable {
        /// The calls, in order.
        private let calls = Mutex<[InnerCall]>([])

        /// The calls that the check saw.
        var seen: [InnerCall] {
            calls.withLock { $0 }
        }

        /// The check: records the call, and allows it.
        var check: InnerCallCheck {
            { [self] call in
                calls.withLock { $0.append(call) }
                return .allow
            }
        }
    }

    /// Makes a `runCode` tool over an empty registry with a check.
    ///
    /// - Parameter check: The check of the host.
    /// - Returns: The tool.
    /// - Throws: An error of the build.
    private static func runCode(checking check: @escaping InnerCallCheck) throws -> MultiTool {
        MultiTool(registry: try MultiTool.Builder(mode: .open).withInnerCallCheck(check).buildRegistry())
    }

    /// Runs a snippet in a session.
    ///
    /// - Parameters:
    ///   - code: The snippet.
    ///   - runCode: The tool.
    ///   - session: The session.
    /// - Returns: The result of the snippet.
    /// - Throws: An error of the call.
    private static func run(_ code: String, on runCode: MultiTool, in session: LeasedSession) async throws -> String {
        try await ToolContext.$current.withValue(session.context) {
            try await runCode.call(arguments: RunCodeArguments(code: code))
        }
    }

    // MARK: - status() and cancel()

    /// One call of a run global and the fact of a rule that must select it.
    struct RunCase: Sendable, CustomTestStringConvertible {
        /// The call in the snippet.
        let call: String

        /// The fact of the rule.
        let fact: OperationFact

        /// The name of the case.
        var testDescription: String { "\(call), actions [\(fact.rawValue)]" }
    }

    /// Each call of `status` and `cancel`, under each rule that must select it.
    static let runCases =
        ["status()", #"status("x")"#].map { RunCase(call: $0, fact: .read) }
        + [OperationFact.read, .change, .network, .delegate].map { RunCase(call: #"cancel("x")"#, fact: $0) }

    @Test("a rule stops status() and cancel()", arguments: runCases)
    func aRuleStopsARunGlobal(_ runCase: RunCase) async throws {
        let runCode = try Self.runCode(checking: PersonRule(actions: [runCase.fact]).check)

        let output = try await Self.run(
            "try { await \(runCase.call); return \"ran\"; } catch (error) { return String(error); }", on: runCode,
            in: LeasedSession(workingDirectory: nil))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("the check sees the path, the arguments and the facts of each run global")
    func theCheckSeesTheRunGlobals() async throws {
        let recorder = Recorder()

        _ = try await Self.run(
            #"await status(); await cancel("x"); return 1;"#, on: try Self.runCode(checking: recorder.check),
            in: LeasedSession(workingDirectory: nil))

        #expect(recorder.seen.map(\.path) == ["status", "cancel"])
        #expect(recorder.seen.map(\.facts) == [[.read], [.read, .change, .network, .delegate]])
        #expect(recorder.seen.last?.argumentsJSON == #"{"completionToken":"x"}"#)
    }

    // MARK: - notify() and progress()

    @Test(
        "a rule stops a notice: it does not reach the person, and the result says so",
        arguments: ["notify", "progress"])
    func aRuleStopsANotice(_ global: String) async throws {
        let session = LeasedSession(workingDirectory: nil)
        let runCode = try Self.runCode(checking: PersonRule(actions: [.send]).check)

        let output = try await Self.run("\(global)(\"\(Self.notice)\"); return 1;", on: runCode, in: session)

        let details = await session.sink.recording.events.map(\.detail)
        #expect(!details.contains(Self.notice), "events: \(details)")
        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("an allowed notice reaches the person, and the check sees its text", arguments: ["notify", "progress"])
    func anAllowedNoticeArrives(_ global: String) async throws {
        let session = LeasedSession(workingDirectory: nil)
        let recorder = Recorder()

        _ = try await Self.run(
            "\(global)(\"\(Self.notice)\"); return 1;", on: try Self.runCode(checking: recorder.check), in: session)

        let details = await session.sink.recording.events.map(\.detail)
        #expect(details.contains(Self.notice), "events: \(details)")
        #expect(recorder.seen.map(\.path) == [global])
        #expect(recorder.seen.map(\.facts) == [[.send]])
        #expect(recorder.seen.first?.argumentsJSON == #"{"detail":"\#(Self.notice)"}"#)
    }

    // MARK: - fullText()

    /// Runs a snippet whose result the budget cuts, and gives the id of the
    /// full text.
    ///
    /// - Parameter runCode: The tool.
    /// - Returns: The id.
    /// - Throws: An error of the call, or a result with no mark.
    private static func cutTextID(on runCode: MultiTool) async throws -> String {
        let cut = try await withModelTextBudget(.units(budget), workingDirectory: nil) {
            try await runCode.call(arguments: RunCodeArguments(code: "return \"x\".repeat(\(longLength));"))
        }
        let match = try #require(cut.firstMatch(of: /fullText\("([0-9A-Z]+)"\)/), "the text was: \(cut)")
        return String(match.1)
    }

    /// A snippet that reads the length of a full text, or gives the error.
    ///
    /// - Parameter id: The JavaScript expression of the id.
    /// - Returns: The snippet.
    private static func lengthSnippet(_ id: String) -> String {
        "try { return String((await fullText(\(id))).length); } catch (error) { return String(error); }"
    }

    @Test("a rule about a read stops fullText()")
    func aRuleStopsFullText() async throws {
        let runCode = try Self.runCode(checking: PersonRule(actions: [.read]).check)
        let id = try await Self.cutTextID(on: runCode)

        let output = try await Self.run(
            Self.lengthSnippet("\"\(id)\""), on: runCode, in: LeasedSession(workingDirectory: nil))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("an allowed fullText() gives the text, and the check sees its id")
    func anAllowedFullTextGivesTheText() async throws {
        let recorder = Recorder()
        let runCode = try Self.runCode(checking: recorder.check)
        let id = try await Self.cutTextID(on: runCode)

        let output = try await Self.run(
            Self.lengthSnippet("\"\(id)\""), on: runCode, in: LeasedSession(workingDirectory: nil))

        #expect(output.contains(String(Self.longLength)), "output: \(output)")
        #expect(recorder.seen.map(\.path) == [MultiTool.fullTextGlobalName])
        #expect(recorder.seen.map(\.facts) == [[.read]])
        #expect(recorder.seen.first?.argumentsJSON == #"{"id":"\#(id)"}"#)
    }

    /// An id that the snippet builds at run time is handed off at the call, one time, as any other id.
    @Test("fullText() of an id that the snippet builds at run time reaches the check one time")
    func aBuiltIDIsHandedOffOnce() async throws {
        let recorder = Recorder()
        let runCode = try Self.runCode(checking: recorder.check)
        let id = try await Self.cutTextID(on: runCode)
        let split = id.index(after: id.startIndex)

        let output = try await Self.run(
            Self.lengthSnippet("\"\(id[..<split])\" + \"\(id[split...])\""), on: runCode,
            in: LeasedSession(workingDirectory: nil))

        #expect(output.contains(String(Self.longLength)), "output: \(output)")
        #expect(recorder.seen.map(\.path) == [MultiTool.fullTextGlobalName])
        #expect(recorder.seen.first?.argumentsJSON == #"{"id":"\#(id)"}"#)
    }

    @Test("a rule about a read stops fullText() of an id that the snippet builds at run time")
    func aRuleStopsABuiltID() async throws {
        let runCode = try Self.runCode(checking: PersonRule(actions: [.read]).check)
        let id = try await Self.cutTextID(on: runCode)
        let split = id.index(after: id.startIndex)

        let output = try await Self.run(
            Self.lengthSnippet("\"\(id[..<split])\" + \"\(id[split...])\""), on: runCode,
            in: LeasedSession(workingDirectory: nil))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(!output.contains(String(Self.longLength)), "output: \(output)")
    }

    // MARK: - The standby answer

    /// A snippet that only stands by gets the open runs of the session with
    /// no call of `status()`. A rule that stops `status()` stops that list too.
    @Test("a rule that stops status() stops the list of the open runs of a standby snippet")
    func aRuleStopsTheStandbyList() async throws {
        let clock = ManualRunClock()
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            try await withScriptedRun(on: stub.context, clock: clock) { running in
                let runCode = try Self.runCode(checking: PersonRule(actions: [.read]).check)

                let output = try await ToolContext.$current.withValue(stub.context) {
                    try await runCode.call(arguments: RunCodeArguments(code: "return 1;"))
                }

                #expect(!output.contains(running.completionToken), "output: \(output)")
            }
        }
    }
}
