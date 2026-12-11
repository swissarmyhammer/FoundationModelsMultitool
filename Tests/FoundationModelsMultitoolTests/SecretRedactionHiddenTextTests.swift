// `SecretRedactionHiddenTextTests` — the redaction of a secret value says when
// it hides more than a secret value (card ^c6wsdym).
//
// The redaction hides the place of a secret value. When the mark takes the
// place of anything else than the value of a key with the name of a field of a
// secret value (a whole text, a part of a text, a value that a variable name
// selects), the redaction says so: `SecretRedaction.hidesText`. A rule that
// needs the text then refuses the call.
//
// No case reads a clock or waits for a time.

import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the flag of a hidden text of the redaction.
@Suite("SecretRedactionHiddenTextTests")
struct SecretRedactionHiddenTextTests {

    // MARK: - Fixtures

    /// The secret value. No redacted value may hold it.
    static let token = MCPSecretValueRefusalTests.token

    /// The mark as a value.
    static let mark = Map.string(SecretArgumentPaths.mark)

    /// The file that the forbidden command of the cases makes.
    static let markerName = "forbidden-marker"

    /// A shell command with the name of a field of a secret value in a comment.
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
}
