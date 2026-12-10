// `SecretRedactionHiddenTextTests` — the redaction of a secret value does not
// hide a call from the rule check of a host (card ^c6wsdym).
//
// The redaction hides the place of a secret value. When it cannot find the
// place in a text that names a field of a secret value, it replaces the whole
// text, and it says so: `SecretRedaction.hidesWholeText` and
// `InnerCall.hidesWholeText`. A rule that needs the text then refuses the
// call. A call of a built-in verb (a shell command, a file) takes no secret
// value of this package, so the check of the host reads its text as it is:
// `git push origin main # headerSecrets` does not pass a rule about `git push`.
//
// Each case uses its own folder. No case reads a clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the flag of a whole hidden text, and for what the rule check of a host reads.
@Suite("SecretRedactionHiddenTextTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct SecretRedactionHiddenTextTests {

    // MARK: - Fixtures

    /// The secret value. No redacted value may hold it.
    static let token = MCPSecretFixtures.token

    /// The mark as a value.
    static let mark = Map.string(SecretArgumentPaths.mark)

    /// The code of the refusal of the rule of the tests.
    static let ruleCode = "RULE_DENIED"

    /// The file that the forbidden command of the tests makes.
    static let markerName = "forbidden-marker"

    /// A shell command that the rule of the tests forbids, with the name of a field of a secret value in a comment.
    static let forbiddenCommand = "touch \(markerName) # headerSecrets"

    /// A document with a secret value that does not parse.
    static let unparsedDocument =
        "mutation { addMCPServer(input: {id: \"r\", headerSecrets: [{name: \"A\", value: \"\(token)\"}]}) { name }"

    /// The calls that the check of the host got.
    final class Recorder: Sendable {
        /// The calls, in order.
        let calls = Mutex<[InnerCall]>([])

        /// The rule of the tests: it refuses a call whose arguments hold a word, and a call whose text it cannot
        /// read.
        ///
        /// - Parameter word: The forbidden word.
        /// - Returns: The check.
        func check(refusing word: String) -> InnerCallCheck {
            { [self] call in
                calls.withLock { $0.append(call) }
                let isDenied = call.hidesWholeText || call.argumentsJSON.contains(word)
                return isDenied ? .deny(code: SecretRedactionHiddenTextTests.ruleCode, message: "No.") : .allow
            }
        }
    }

    /// A `runCode` tool with files, the shell and the `mcpServers` tool, and the rule of the tests.
    private struct Setup {
        /// The work folder of the files and of the shell.
        let root: URL

        /// The calls that the check got.
        let recorder = Recorder()

        /// The `runCode` tool.
        let tool: MultiTool

        /// Makes a setup.
        ///
        /// - Parameter word: The word that the rule forbids.
        /// - Throws: An error of a capability or of the registry.
        init(refusing word: String) throws {
            root = TestSupport.makeTemporaryDirectory(named: "SecretRedactionHiddenTextTests")
            let state = try ShellState(preferredDirectory: root.appendingPathComponent(".shell"))
            var runner = ShellRunner(state: state, registry: ProcessRegistry())
            runner.defaultWorkingDirectory = root.path
            let servers = try MCPServersTool(registry: MCPServerRegistry(storage: InMemoryMCPServerStorage())) { _ in
                true
            }
            let registry = try MultiTool.Builder(mode: .open)
                .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
                .withCapability(ShellCapability(runner: runner))
                .withOperationTool(noun: servers.name, tool: servers)
                .withInnerCallCheck(recorder.check(refusing: word))
                .buildRegistry()
            tool = MultiTool(registry: registry)
        }

        /// Runs a call in a snippet, and gives the text of its error when it fails.
        ///
        /// - Parameter call: The call, for example `tools.shell.execute({ command: "ls" })`.
        /// - Returns: The answer of `runCode`.
        /// - Throws: What the call of `runCode` throws.
        func run(_ call: String) async throws -> String {
            try await KeepingNoticeSink.withSession { _ in
                try await tool.call(
                    arguments: RunCodeArguments(
                        code: "try { await \(call); return \"ran\"; } catch (error) { return String(error); }"))
            }
        }

        /// The calls that the check got.
        var calls: [InnerCall] {
            recorder.calls.withLock { $0 }
        }
    }

    // MARK: - The flag of the redaction

    @Test(
        "redaction says that it hides a whole text when it cannot find the place of the secret value",
        arguments: [
            ["command": .string(forbiddenCommand)],
            ["code": "const headerSecrets = [\"x\"]; return headerSecrets;"],
            ["query": .string(unparsedDocument)],
            .string(forbiddenCommand),
        ] as [Map])
    func redactionSaysThatItHidesAWholeText(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(redaction.hidesWholeText, "redaction: \(redaction)")
        #expect(redaction.value == SecretArgumentPaths.redact(value))
    }

    @Test(
        "redaction that hides only the place of each secret value says that it hides no whole text",
        arguments: [
            ["op": "add mcp server", "headerSecrets": [["name": "A", "value": .string(token)]]],
            ["query": .string("mutation { addMCPServer(input: {headerSecrets: [{value: \"\(token)\"}]}) { name } }")],
            .string("{\"input\": {\"envSecrets\": \"\(token)\"}}"),
        ] as [Map])
    func redactionOfAPlaceHidesNoWholeText(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(!redaction.hidesWholeText, "redaction: \(redaction)")
        #expect(!"\(redaction.value)".contains(Self.token), "redaction: \(redaction)")
    }

    @Test("redaction of a value with no secret keeps it and says that it hides no whole text")
    func redactionKeepsAValueWithNoSecret() {
        let value: Map = ["command": "git push origin main", "headers": ["A": "b"]]

        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(redaction.value == value && !redaction.hidesWholeText)
    }

    @Test(
        "redaction replaces a secret field in each spelling that the mcpServers tool refuses",
        arguments: ["header_secrets", "HeaderSecrets", "header-secrets", "headerSecret", "env_secrets"])
    func redactionReadsEachSpelling(_ key: String) {
        let value: Map = .dictionary(["op": "add mcp server", key: .string(Self.token)])

        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(redaction.value == .dictionary(["op": "add mcp server", key: Self.mark]))
        #expect(!redaction.hidesWholeText)
    }

    // MARK: - The rule check of the host

    @Test("a rule about a command refuses a shell command that names a secret field, and the command does not run")
    func aRuleSeesACommandThatNamesASecretField() async throws {
        let setup = try Setup(refusing: "touch")

        let output = try await setup.run("tools.shell.execute({ command: \"\(Self.forbiddenCommand)\" })")

        #expect(output.contains(Self.ruleCode), "output: \(output)")
        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent(Self.markerName).path))
    }

    @Test("the check reads a shell command that names a secret field as it is, with no hidden text")
    func theCheckReadsACommandAsItIs() async throws {
        let setup = try Setup(refusing: "touch")

        _ = try await setup.run("tools.shell.execute({ command: \"\(Self.forbiddenCommand)\" })")

        let call = try #require(setup.calls.first)
        #expect(call.argumentsJSON.contains(Self.forbiddenCommand) && !call.hidesWholeText, "call: \(call)")
    }

    @Test("the check reads the path of a file write whose content names a secret field")
    func theCheckReadsThePathOfAWrite() async throws {
        let setup = try Setup(refusing: "protected.txt")

        let output = try await setup.run(
            "tools.files.write({ path: \"protected.txt\", content: \"let headerSecrets = 1\" })")

        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }

    @Test("an inner call whose text the redaction hides says so, and a rule that needs the text refuses it")
    func aHiddenInnerCallIsRefused() async throws {
        let setup = try Setup(refusing: "no-such-word")

        let output = try await setup.run("tools.graphql(`\(Self.unparsedDocument)`)")

        let call = try #require(setup.calls.first)
        #expect(call.hidesWholeText && !call.argumentsJSON.contains(Self.token), "call: \(call)")
        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }
}
