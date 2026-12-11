// `SecretRedactionHiddenTextTests` — the redaction of a secret value does not
// hide a call from the rule check of a host (card ^c6wsdym).
//
// The redaction hides the place of a secret value. When the mark takes the
// place of anything else than the value of a key with the name of a field of a
// secret value (a whole text, a part of a text, a value that a variable name
// selects), the redaction says so: `SecretRedaction.hidesText` and
// `InnerCall.hidesText`. A rule that needs the text then refuses the call. A
// call of a built-in verb (a shell command, a file) takes no secret value of
// this package, so the check of the host reads each text of it as it is:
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

    /// A text that is a GraphQL document with a variable `$command` in a field of a secret value.
    static let documentNamingCommand = "query($command: A) { f(a: {headerSecrets: $command}) }"

    /// A forbidden shell command that is also a GraphQL document: the shell runs the `touch` line, and GraphQL reads
    /// that line as the default of a field of a secret value.
    static let commandThatIsADocument = """
        query x#'
        ($v: T = {headerSecrets: \"\"\"
        '
        touch \(markerName)
        : '\"\"\"}) { a }
        #'
        """

    /// The JSON text of a text, which a snippet reads as a string.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    /// - Throws: An error of the encoder.
    static func literal(_ text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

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
                let isDenied = call.hidesText || call.argumentsJSON.contains(word)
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
        "redaction says that it hides a text when the mark takes more than the value of a secret key",
        arguments: [
            ["command": .string(forbiddenCommand)],
            ["code": "const headerSecrets = [\"x\"]; return headerSecrets;"],
            ["query": .string(unparsedDocument)],
            .string(forbiddenCommand),
            ["command": "touch x", "x": .string(documentNamingCommand)],
            ["command": .string(commandThatIsADocument)],
            ["query": .string("mutation { addMCPServer(input: {headerSecrets: [{value: \"\(token)\"}]}) { name } }")],
            ["environment": ["ENV_SECRET": "rm -rf x"]],
            ["environment": .string("{\"envSecrets\": \"$(rm -rf x)\"}")],
            [
                "query": "mutation($envSecrets: String!) { files { delete(input: {path: $envSecrets}) { path } } }",
                "variables": ["envSecrets": "/Users/me/important.txt"],
            ],
            ["command": "eval \"$envSecrets\"", "env": ["envSecrets": "rm -rf x"]],
            ["headerSecrets": ["command": "rm -rf x"]],
        ] as [Map])
    func redactionSaysThatItHidesAText(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(redaction.hidesText, "redaction: \(redaction)")
        #expect(redaction.value == SecretArgumentPaths.redact(value))
    }

    @Test(
        "redaction that hides only the values of the secret keys says that it hides no text",
        arguments: [
            ["op": "add mcp server", "headerSecrets": [["name": "A", "value": .string(token)]]],
            ["input": ["headerSecrets": [["name": "A", "value": .string(token)]], "id": "r"]],
            .string("{\"input\": {\"envSecrets\": [{\"name\": \"A\", \"value\": \"\(token)\"}]}}"),
        ] as [Map])
    func redactionOfASecretKeyHidesNoText(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(!redaction.hidesText, "redaction: \(redaction)")
        #expect(!"\(redaction.value)".contains(Self.token), "redaction: \(redaction)")
    }

    @Test(
        "redaction of a value with no secret keeps it and says that it hides no text",
        arguments: [
            ["command": "git push origin main", "headers": ["A": "b"]],
            ["command": "echo $ENV_SECRET $header_secrets"],
            ["command": "echo \"${ENV_SECRET}\""],
            ["note": "Check the request header. Secrets are never logged."],
            ["command": "cat .env\n# secrets live elsewhere"],
            ["command": "source .env; secrets list"],
            ["code": "const key = process.env.SECRET"],
            ["code": "export default { env: secrets }"],
            ["command": "cat config/env/secrets.yml"],
            ["path": "src/env/secret.test.ts"],
            ["command": "echo \"$env_secrets\" > out.txt"],
            ["command": "echo $env_secrets | cat"],
            ["command": "echo $env_secrets\necho done"],
            ["command": "(test -n $env_secrets) && echo set"],
        ] as [Map])
    func redactionKeepsAValueWithNoSecret(_ value: Map) {

        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(redaction.value == value && !redaction.hidesText)
    }

    @Test(
        "redaction replaces a secret field in each spelling that the mcpServers tool refuses",
        arguments: ["header_secrets", "HeaderSecrets", "header-secrets", "headerSecret", "env_secrets"])
    func redactionReadsEachSpelling(_ key: String) {
        let value: Map = .dictionary(["op": "add mcp server", key: .string(Self.token)])

        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(redaction.value == .dictionary(["op": "add mcp server", key: Self.mark]))
    }

    @Test(
        "redaction removes the value of a secret field of a document in each spelling",
        arguments: ["header_secrets", "headerSecret", "HeaderSecrets"])
    func redactionReadsEachSpellingOfADocument(_ field: String) {
        let query = "mutation { addMCPServer(input: {id: \"r\", \(field): [{value: \"\(Self.token)\"}]}) { name } }"

        let redaction = SecretArgumentPaths.redaction(of: ["query": .string(query)])

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redaction: \(redaction)")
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
        #expect(call.argumentsJSON.contains(Self.forbiddenCommand) && !call.hidesText, "call: \(call)")
    }

    @Test("the check reads the path of a file write whose content names a secret field")
    func theCheckReadsThePathOfAWrite() async throws {
        let setup = try Setup(refusing: "protected.txt")

        let output = try await setup.run(
            "tools.files.write({ path: \"protected.txt\", content: \"let headerSecrets = 1\" })")

        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }

    @Test("an extra argument with a variable name of a secret field does not hide the command from a rule")
    func aVariableNameDoesNotHideACommand() async throws {
        let setup = try Setup(refusing: "touch")

        let extra = try Self.literal(Self.documentNamingCommand)

        let output = try await setup.run(
            "tools.shell.execute({ command: \"touch \(Self.markerName)\", x: \(extra) })")

        #expect(output.contains(Self.ruleCode), "output: \(output)")
        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent(Self.markerName).path))
    }

    @Test("a shell command that is also a GraphQL document does not hide its command from a rule")
    func aDocumentDoesNotHideACommand() async throws {
        let setup = try Setup(refusing: "touch")

        let command = try Self.literal(Self.commandThatIsADocument)

        let output = try await setup.run("tools.shell.execute({ command: \(command) })")

        #expect(output.contains(Self.ruleCode), "output: \(output)")
        #expect(!FileManager.default.fileExists(atPath: setup.root.appendingPathComponent(Self.markerName).path))
    }

    @Test("the check does not get the value of a secret key that a snippet gives to a built-in verb")
    func aSecretKeyOfABuiltInVerbIsMarked() async throws {
        let setup = try Setup(refusing: "no-such-word")

        _ = try await setup.run("tools.shell.execute({ command: \"true\", headerSecrets: \"\(Self.token)\" })")

        let call = try #require(setup.calls.first)
        #expect(!call.argumentsJSON.contains(Self.token) && !call.hidesText, "call: \(call)")
    }

    @Test("a graphql call whose variable name selects its own document says that it hides a text")
    func aVariableNameOfTheDocumentSaysThatItHidesAText() async throws {
        let setup = try Setup(refusing: "no-such-word")

        let output = try await setup.run(
            "tools.graphql(`mutation($query: [MCPServerSettingInput!]) { mcpServers { "
                + "update(input: {id: \"a\", headerSecrets: $query}) { id } } }`)")

        let call = try #require(setup.calls.first)
        #expect(call.hidesText && output.contains(Self.ruleCode), "call: \(call) output: \(output)")
    }

    @Test("an inner call with any mark says that it hides a text, also for the value of a secret key")
    func eachMarkOfAnInnerCallSaysThatItHidesAText() async throws {
        let setup = try Setup(refusing: "no-such-word")

        _ = try await setup.run(
            "tools.graphql(\"{ __typename }\", {envSecrets: [{name: \"A\", value: \"\(Self.token)\"}]})")

        let call = try #require(setup.calls.first)
        #expect(call.hidesText && !call.argumentsJSON.contains(Self.token), "call: \(call)")
    }

    /// Calls of `tools.graphql` that give a secret value in an argument with no input object.
    static let secretArgumentCalls = [
        "tools.graphql(`mutation { mcpServers { add(id: \"a\", headerSecrets: \"\(token)\") { id } } }`)",
        "tools.graphql(`{ __typename @include(envSecrets: \"\(token)\") }`)",
        "tools.graphql(`mutation($h: String) { mcpServers { add(headerSecrets: $h) { id } } }`, {h: \"\(token)\"})",
    ]

    @Test(
        "the check gets no secret value of an argument with no input object, and a rule refuses the call",
        arguments: secretArgumentCalls)
    func aSecretArgumentOfAnInnerCall(_ call: String) async throws {
        let setup = try Setup(refusing: "no-such-word")

        let output = try await setup.run(call)

        let seen = try #require(setup.calls.first)
        #expect(seen.hidesText && !seen.argumentsJSON.contains(Self.token), "call: \(seen)")
        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }

    @Test(
        "the check gets no secret value of a text that cannot be read, in each key form, and a rule refuses the call",
        arguments: SecretKeyForms.texts)
    func aKeyFormOfAnInnerCall(_ text: String) async throws {
        let setup = try Setup(refusing: "no-such-word")

        let output = try await setup.run("tools.graphql(\(try Self.literal(text)))")

        let seen = try #require(setup.calls.first)
        #expect(seen.hidesText && !seen.argumentsJSON.contains(Self.token), "call: \(seen)")
        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }

    @Test("the check gets no secret value of a key that a snippet computes, and a rule refuses the call")
    func aComputedKeyOfAnInnerCall() async throws {
        let setup = try Setup(refusing: "no-such-word")

        let output = try await setup.run(
            "tools.graphql(\"{ __typename }\", {[[\"hea\", \"der\", \"Sec\", \"rets\"].join(\"\")]: \"\(Self.token)\"})")

        let seen = try #require(setup.calls.first)
        #expect(seen.hidesText && !seen.argumentsJSON.contains(Self.token), "call: \(seen)")
        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }

    @Test("the check gets a JSON object for arguments that the redaction hides")
    func hiddenArgumentsOfAnInnerCallAreAJSONObject() async throws {
        let setup = try Setup(refusing: "no-such-word")

        _ = try await setup.run("tools.graphql(\"{ __typename }\", {note: \"--env-secrets\"})")

        let seen = try #require(setup.calls.first)
        let object = try? JSONDecoder().decode([String: String].self, from: Data(seen.argumentsJSON.utf8))
        #expect(seen.hidesText && object?.values.allSatisfy { $0 == SecretArgumentPaths.mark } == true, "call: \(seen)")
    }

    @Test("a redacted JSON text keeps its keys in order and its slashes as they are")
    func aRedactedJSONTextKeepsItsForm() {
        let text = #"{"path":"/etc/hosts","headerSecrets":"\#(Self.token)","a":"b"}"#

        let redacted = SecretArgumentPaths.redaction(ofJSONText: text).text

        #expect(redacted == #"{"a":"b","headerSecrets":"\#(SecretArgumentPaths.mark)","path":"/etc/hosts"}"#)
    }

    @Test("an inner call whose text the redaction hides says so, and a rule that needs the text refuses it")
    func aHiddenInnerCallIsRefused() async throws {
        let setup = try Setup(refusing: "no-such-word")

        let output = try await setup.run("tools.graphql(`\(Self.unparsedDocument)`)")

        let call = try #require(setup.calls.first)
        #expect(call.hidesText && !call.argumentsJSON.contains(Self.token), "call: \(call)")
        #expect(output.contains(Self.ruleCode), "output: \(output)")
    }
}
