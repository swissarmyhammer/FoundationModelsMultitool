// `InnerCallDeclaredFactsTests` — a rule of a person selects each built-in
// call that does the thing of the rule (card ^ftyzq2z):
//
// - A web call sends a request over the network, and the text of the model
//   goes out with it: the query of a search, and the url of a read.
// - A call that changes something can also show data in its answer: the lines
//   of an edited file, the files of a snapshot, the messages of an inbox.
//   Such a call has the fact `read`.
// - A patch of `edit file` can delete a file, and a share is a link in
//   iCloud, over the network.
//
// Each case runs a snippet through the check of the host before each call,
// with a deny rule of a person (`PersonRule`). A denied call does not run.
// The url of each read is an address that the address guard refuses, and the
// web has no search provider, so no case sends a request.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the facts of the built-in calls of a snippet.
@Suite("InnerCallDeclaredFactsTests", .ownsTemporaryDirectories)
struct InnerCallDeclaredFactsTests {
    /// The name of the temporary folders of the cases.
    private static let directoryName = "InnerCallDeclaredFactsTests"

    /// The url of a read of the web, which the address guard refuses.
    private static let refusedURL = "http://127.0.0.1/"

    /// The registry of a case.
    enum Surface: String, Sendable {
        /// The built-in verbs of the capabilities, for example `tools.files.patch`.
        case capabilities

        /// The verbs of the operation tools, for example `tools.web.read`.
        case operationTools
    }

    /// One call of a snippet and the fact of a rule that must select it.
    struct FactCase: Sendable, CustomTestStringConvertible {
        /// The registry of the call.
        let surface: Surface

        /// The call in the snippet.
        let call: String

        /// The fact of the rule.
        let fact: OperationFact

        /// The name of the case.
        var testDescription: String { "\(surface.rawValue) \(call), actions [\(fact.rawValue)]" }
    }

    /// Each call of the web of a surface, under a rule about the network and a
    /// rule about a send.
    private static func webCases(_ surface: Surface, readVerb: String) -> [FactCase] {
        [#"tools.web.search({ query: "swift" })"#, #"tools.web.\#(readVerb)({ url: "\#(refusedURL)" })"#]
            .flatMap { call in
                [OperationFact.network, .send].map { FactCase(surface: surface, call: call, fact: $0) }
            }
    }

    /// The calls of the web, of each surface.
    static let webCases =
        webCases(.operationTools, readVerb: "read") + webCases(.capabilities, readVerb: "fetch")

    /// Each call that changes something and shows data in its answer, under a
    /// rule about a read.
    static let readCases = [
        #"tools.files.edit({ path: "code.txt", find: ["two"], replace: ["TWO"] })"#,
        #"tools.files.patch({ patch: "*** Begin Patch\n*** End Patch" })"#,
        #"tools.files.write({ path: "new.txt", content: "x" })"#,
        #"tools.files.removeDirectory({ path: "folder" })"#,
        "tools.snapshots.take({})",
        "tools.snapshots.rollback({ index: 1 })",
    ].map { FactCase(surface: .capabilities, call: $0, fact: .read) }
        + [
            #"tools.files.edit({ path: "code.txt", find: ["two"], replace: ["TWO"] })"#,
            #"tools.sessions.sendMessage({ to: "@nobody", message: "hi" })"#,
            #"tools.mcpServers.add({ id: "probe", command: "/usr/bin/true" })"#,
        ].map { FactCase(surface: .operationTools, call: $0, fact: .read) }

    /// A patch of `edit file` that deletes a file, under a rule about a
    /// delete, and each share call, under a rule about the network.
    static let effectCases =
        [
            FactCase(
                surface: .operationTools,
                call: #"tools.files.edit({ patch: "*** Begin Patch\n*** Delete File: code.txt\n*** End Patch" })"#,
                fact: .delete)
        ]
        + ["showShare", "addShare", "editShare", "removeShare"].map {
            FactCase(surface: .operationTools, call: "tools.sessions.\($0)({})", fact: .network)
        }

    /// The `runCode` tool of a surface, with the check of a rule.
    ///
    /// - Parameters:
    ///   - surface: The surface.
    ///   - rule: The rule of the check of the host.
    /// - Returns: The tool.
    /// - Throws: An error of the build.
    private static func runCode(_ surface: Surface, under rule: PersonRule) throws -> MultiTool {
        let root = TestSupport.makeTemporaryDirectory(named: directoryName)
        let builder: MultiTool.Builder
        switch surface {
        case .capabilities:
            try NounVerbCallFixtures.seed(root)
            let snapshots = SnapshotStore(directory: root.appendingPathComponent("snapshots"))
            builder = try MultiTool.Builder(mode: .open)
                .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
                .withCapability(SnapshotsCapability(store: snapshots))
                .withWeb(configuration: WebConfiguration(providers: []))
        case .operationTools:
            builder = try NounVerbCallFixtures.makeBuilder(root: root)
        }
        return MultiTool(registry: try builder.withInnerCallCheck(rule.check).buildRegistry())
    }

    /// Runs the call of a case under the rule of its fact.
    ///
    /// - Parameter factCase: The case.
    /// - Returns: `ran` when the call ran, else the text of its error.
    /// - Throws: An error of the build or of the snippet.
    private static func output(of factCase: FactCase) async throws -> String {
        let tool = try runCode(factCase.surface, under: PersonRule(actions: [factCase.fact]))
        return try await tool.call(
            arguments: RunCodeArguments(
                code: "try { await \(factCase.call); return \"ran\"; } catch (error) { return String(error); }"))
    }

    @Test("a rule about the network or a send selects each web call", arguments: webCases)
    func aRuleSelectsTheWebCall(_ factCase: FactCase) async throws {
        let output = try await Self.output(of: factCase)

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("a rule about a read selects a change that shows data", arguments: readCases)
    func aReadRuleSelectsTheChange(_ factCase: FactCase) async throws {
        let output = try await Self.output(of: factCase)

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("a rule about a delete or the network selects a call that does it", arguments: effectCases)
    func aRuleSelectsTheEffect(_ factCase: FactCase) async throws {
        let output = try await Self.output(of: factCase)

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }
}
