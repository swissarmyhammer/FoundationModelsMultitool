// `InnerCallCheckTests` — the check of the host before each call inside a
// `runCode` snippet (card ^drzap7y).
//
// Each case uses its own temporary folder, its own shell store, a web stub
// that answers each request (no request goes to the network), and an MCP
// server on an in-memory transport. A denied shell command would make a marker
// file; the case reads the disk after the run. No case waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport
import FoundationModelsHooks

/// Tests for ``InnerCallCheck`` and `MultiTool.Builder.withInnerCallCheck(_:)`.
@Suite("InnerCallCheckTests", .ownsTemporaryDirectories)
struct InnerCallCheckTests {
    /// The code of a denial of the tests.
    private static let code = "RULE_DENIED"

    /// The message of a denial of the tests.
    private static let message = "The rule no-shell denies this call."

    /// The name of the marker file that a shell command of the tests makes.
    private static let markerName = "marker.txt"

    /// The name of the MCP server of the tests.
    private static let serverName = "scripted"

    /// The calls that the check saw, and the paths that it denies.
    private final class Recorder: Sendable {
        /// The calls, in order.
        private let calls = Mutex<[InnerCall]>([])

        /// The paths that the check denies, or `nil` to deny each path.
        private let denied: Set<String>?

        /// Makes a recorder.
        ///
        /// - Parameter denied: The paths to deny, or `nil` to deny each path.
        init(denying denied: Set<String>?) {
            self.denied = denied
        }

        /// The calls that the check saw.
        var seen: [InnerCall] {
            calls.withLock { $0 }
        }

        /// The check: records the call, and denies it when its path is denied.
        var check: InnerCallCheck {
            { [self] call in
                calls.withLock { $0.append(call) }
                let isDenied = denied.map { $0.contains(call.path) } ?? true
                return isDenied ? .deny(code: InnerCallCheckTests.code, message: InnerCallCheckTests.message) : .allow
            }
        }
    }

    /// A `runCode` tool with files, the shell, web over a stub, sessions and
    /// one MCP server, and the check of a recorder.
    private struct Setup {
        /// The work folder of the files and of the shell.
        let root: URL

        /// The `runCode` tool.
        let tool: MultiTool

        /// The registry of the tool.
        let registry: MultiTool.Registry

        /// The scripted MCP server, which stays alive for the case.
        let scripted: Any

        /// The web stub, which stays alive for the case.
        let stub: WebStub

        /// Makes a setup.
        ///
        /// - Parameter recorder: The recorder whose check the builder gets, or
        ///   `nil` for no check.
        init(recorder: Recorder?) async throws {
            root = TestSupport.makeTemporaryDirectory(named: "InnerCallCheckTests")
            let state = try ShellState(preferredDirectory: root.appendingPathComponent(".shell"))
            var runner = ShellRunner(state: state, registry: ProcessRegistry())
            runner.defaultWorkingDirectory = root.path
            stub = WebStub(routes: [try WebRun.searchURL(): WebRun.searchReply(hitting: [])])
            let (scripted, server) = try await MCPTestSupport.connectedLoopbackMCPServer(
                over: .inMemory, name: InnerCallCheckTests.serverName)
            self.scripted = scripted
            var builder = try await MultiTool.Builder(mode: .open)
                .withFiles(root: root, folderWatch: .none)
                .withCapability(try ShellCapability(runner: runner))
                .withWeb(
                    configuration: stub.inPageDirectory(
                        WebConfiguration(providers: [.braveAPI(.literal(WebRun.testKey))])),
                    sessionConfiguration: stub.sessionConfiguration)
                .withSessions(try SessionsTool(directory: InMemorySessionDirectory()))
                .withMCP(servers: [server])
            if let recorder {
                builder = builder.withInnerCallCheck(recorder.check)
            }
            registry = try builder.buildRegistry()
            let searchTools = try SearchToolsTool(registry: registry, selection: nil)
            tool = MultiTool(registry: registry, searchTools: searchTools)
        }

        /// The marker file that a shell command of the tests makes.
        var marker: URL {
            root.appendingPathComponent(InnerCallCheckTests.markerName)
        }

        /// Runs a snippet.
        ///
        /// - Parameter code: The snippet.
        /// - Returns: The answer of `runCode`.
        func run(_ code: String) async throws -> String {
            try await tool.call(arguments: RunCodeArguments(code: code))
        }
    }

    /// The snippet that makes the marker file with the shell, and gives the
    /// text of the error when the call fails.
    private static let touchSnippet = """
        try { await tools.shell.run({ command: "touch \(markerName)" }); return "ran"; } \
        catch (error) { return "denied: " + String(error); }
        """

    // MARK: - The shell

    @Test("a denied shell command does not run, and the snippet gets the code, the message and the retry rule")
    func aDeniedShellCommandDoesNotRun() async throws {
        let recorder = Recorder(denying: ["shell.run"])
        let setup = try await Setup(recorder: recorder)

        let output = try await setup.run(Self.touchSnippet)

        #expect(!FileManager.default.fileExists(atPath: setup.marker.path))
        #expect(output.contains("denied: "), "output: \(output)")
        #expect(output.contains(Self.code) && output.contains(Self.message), "output: \(output)")
        #expect(output.contains("A retry of the same call gives the same result"), "output: \(output)")
        let call = try #require(recorder.seen.first { $0.path == "shell.run" })
        #expect(call.argumentsJSON.contains("touch \(Self.markerName)"), "arguments: \(call.argumentsJSON)")
    }

    @Test("an allowed shell command runs")
    func anAllowedShellCommandRuns() async throws {
        let recorder = Recorder(denying: [])
        let setup = try await Setup(recorder: recorder)

        let output = try await setup.run(Self.touchSnippet)

        #expect(FileManager.default.fileExists(atPath: setup.marker.path), "output: \(output)")
        #expect(recorder.seen.map(\.path).contains("shell.run"))
    }

    @Test("with no check, a shell command runs as before")
    func withNoCheckACommandRuns() async throws {
        let setup = try await Setup(recorder: nil)

        _ = try await setup.run(Self.touchSnippet)

        #expect(FileManager.default.fileExists(atPath: setup.marker.path))
    }

    // MARK: - The operation

    @Test(
        "the check sees the declared operation of a tools.<noun>.<verb> call of a snippet",
        arguments: NounVerbCallFixtures.calls)
    func theCheckSeesTheOperationOfAVerbCall(_ call: NounVerbCall) async throws {
        let recorder = Recorder(denying: nil)
        let registry = try NounVerbCallFixtures.makeBuilder().withInnerCallCheck(recorder.check).buildRegistry()
        try #require(registry.tools[call.path] is OperationVerbTool, "paths: \(registry.tools.keys.sorted())")

        _ = try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: call.snippet))

        #expect(recorder.seen.map { $0.operation?.opString } == [call.operation])
    }

    @Test("searchTools runs no operation, so the check sees none")
    func theCheckSeesNoOperation() async throws {
        let recorder = Recorder(denying: nil)
        let setup = try await Setup(recorder: recorder)

        _ = try await setup.run(#"try { await tools.searchTools({ task: "x" }); } catch (error) {} return 1;"#)

        let seen = try #require(
            recorder.seen.first { $0.path == MultiTool.searchToolsPath }, "seen: \(recorder.seen.map(\.path))")
        #expect(seen.operation == nil)
    }

    /// A call of `tools.runCode` in a snippet runs nothing: the decision of
    /// the user (2026-12-07), "No nesting". Thus no check of the host sees it.
    @Test("a call of tools.runCode in a snippet runs nothing, so the check does not see it")
    func theCheckDoesNotSeeARefusedRunCode() async throws {
        let recorder = Recorder(denying: nil)
        let setup = try await Setup(recorder: recorder)

        _ = try await setup.run(#"try { await tools.runCode("return 1;"); } catch (error) {} return 1;"#)

        #expect(recorder.seen.map(\.path) == [])
    }

    @Test("a tool of one operation that a host adds has the operation of that operation")
    func aSingleOperationToolOfTheHostHasItsOperation() async throws {
        let recorder = Recorder(denying: nil)
        let registry = try MultiTool.Builder(mode: .open)
            .addGroup(named: ProbeOperationTool.group, [ProbeOperationTool()])
            .withInnerCallCheck(recorder.check)
            .buildRegistry()

        _ = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: "try { await tools.\(ProbeOperationTool.group).\(ProbeOperationTool.toolName)({}); } "
                    + "catch (error) {} return 1;"))

        let seen = try #require(recorder.seen.first, "the check saw no call")
        #expect(seen.operation == ProbeOperationTool.descriptor)
    }

    /// One form of a shell call in a snippet: positional, with an other name of
    /// the key, or as an array of words.
    static let commandForms = [
        #"tools.shell.run("touch \#(markerName)")"#,
        #"tools.shell.run({ cmd: "touch \#(markerName)" })"#,
        #"tools.shell.run({ command: ["touch", "\#(markerName)"] })"#,
    ]

    @Test("the check gets the command under its own key, in each form of the call", arguments: commandForms)
    func theCheckGetsTheFinalArguments(_ form: String) async throws {
        let recorder = Recorder(denying: ["shell.run"])
        let setup = try await Setup(recorder: recorder)

        _ = try await setup.run("try { await \(form); } catch (error) {} return 1;")

        let call = try #require(recorder.seen.first { $0.path == "shell.run" })
        let data = try #require(call.argumentsJSON.data(using: .utf8))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["command"] as? String == "touch \(Self.markerName)", "arguments: \(call.argumentsJSON)")
        #expect(!FileManager.default.fileExists(atPath: setup.marker.path))
    }

    // MARK: - Each path

    /// Arguments that pass the validation of a tool: a value of its type for
    /// each required field, and the first value of an enum. With them, a call
    /// reaches the check, which runs after the validation and before the tool.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The arguments as a JSON object text.
    /// - Throws: An error when the schema of the tool does not encode.
    private static func sampleArguments(of tool: any Tool) throws -> String {
        let data = try JSONEncoder().encode(tool.parameters)
        let schema = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
        var arguments: [String: Any] = [:]
        for name in schema["required"] as? [String] ?? [] {
            let property = properties[name] ?? [:]
            if let values = property["enum"] as? [Any], let first = values.first {
                arguments[name] = first
                continue
            }
            switch property["type"] as? String {
            case "integer", "number": arguments[name] = 1
            case "boolean": arguments[name] = true
            case "array": arguments[name] = ["x"]
            case "object": arguments[name] = [String: Any]()
            default: arguments[name] = "x"
            }
        }
        let text = try JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys])
        return String(decoding: text, as: UTF8.self)
    }

    @Test("each path that a snippet can reach passes the check: each verb, each operation, each MCP tool, and more")
    func eachPathPassesTheCheck() async throws {
        let recorder = Recorder(denying: nil)
        let setup = try await Setup(recorder: recorder)
        let paths = Set(setup.registry.tools.keys)
        let calls = try paths.sorted().map { path in
            let access = path.split(separator: ".").map { "[\"\($0)\"]" }.joined()
            let arguments = try Self.sampleArguments(of: try #require(setup.registry.tools[path]))
            return "try { await tools\(access)(\(arguments)); } catch (error) {}"
        }
        let extra = [#"try { await tools.searchTools({ task: "x" }); } catch (error) {}"#]

        _ = try await setup.run((calls + extra).joined(separator: "\n") + "\nreturn 1;")

        let seen = Set(recorder.seen.map(\.path))
        #expect(paths.subtracting(seen).sorted() == [])
        #expect(seen.contains(MultiTool.searchToolsPath))
        let kinds = paths.compactMap { setup.registry.tools[$0] }
        #expect(kinds.contains { $0 is OperationVerbTool })
        #expect(kinds.contains { $0 is MCPTool })
    }
}

/// A tool of a host that is one operation, which reads: a `SingleOperationTool`
/// that is not a verb of this package.
struct ProbeOperationTool: SingleOperationTool {
    /// The group that the host adds the tool under.
    static let group = "probe"

    /// The name of the tool, which is its verb in the group.
    static let toolName = "look"

    /// The one operation of the tool.
    static let descriptor = OperationDescriptor(
        verb: toolName, noun: group, opString: "\(toolName) \(group)", description: "Looks at the probe.",
        parameters: [], isReadOnly: true)

    /// The arguments of the tool: none.
    @Generable
    struct Arguments {}

    /// The name of the tool: ``toolName``.
    let name = toolName

    /// The description of the tool: the description of ``descriptor``.
    let description = descriptor.description

    /// The one operation of the tool.
    var operation: OperationDescriptor { Self.descriptor }

    /// Gives an empty answer.
    ///
    /// - Parameter arguments: No argument.
    /// - Returns: An empty text.
    func call(arguments: Arguments) async throws -> String {
        ""
    }
}
