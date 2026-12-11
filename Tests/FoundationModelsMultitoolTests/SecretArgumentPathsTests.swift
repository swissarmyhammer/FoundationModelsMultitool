// `SecretArgumentPathsTests` — the public list of the argument paths that
// carry a secret value, and the redaction of their values, for a host such as
// ACPAgent: its hooks, its transcript and its telemetry must not hold a
// secret value that a model gave (the user's D100 (d)).
//
// The list comes from the same source as `ModelSecretValueCheck`, so the
// paths that the list names are the paths that the check refuses. The
// redaction replaces each value at those paths with a fixed mark: in a
// literal of a document, in a default of a variable, in a variable that such a
// field names, in the variables at each depth, and in the text of a JSON
// object. It keeps each other value. No case reads a clock or waits for a time.

import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the list of the argument paths of a secret value and their redaction.
@Suite("SecretArgumentPathsTests")
struct SecretArgumentPathsTests {

    // MARK: - Fixtures

    /// The secret value. No redacted value may hold it.
    static let token = MCPSecretValueRefusalTests.token

    /// The mark of a redacted value, as a GraphQL string literal.
    static let markLiteral = "\"\(SecretArgumentPaths.mark)\""

    /// The variable value of one secret setting.
    static let secretSettings: Map = [["name": "Authorization", "value": .string(token)]]

    /// The GraphQL list of one secret setting.
    static let secretSettingsLiteral = "[{name: \"Authorization\", value: \"\(token)\"}]"

    /// A document whose add takes its input in the variable `$input`.
    static let inputDocument = "mutation($input: AddMCPServerInput!) { addMCPServer(input: $input) { name } }"

    /// The text of the document of an add with this input object.
    ///
    /// - Parameter input: The input object.
    /// - Returns: The document.
    static func addDocument(_ input: String) -> String {
        "mutation { addMCPServer(input: \(input)) { name } }"
    }

    /// Each `(mutation, argument, input field)` of the `mcpServers` schema that the check refuses for a call of a
    /// model that gives a value in that input field.
    ///
    /// - Returns: The refused paths.
    /// - Throws: An error of the parse of the SDL.
    static func refusedPathsOfTheSchema() throws -> Set<SecretArgumentPath> {
        Set(
            try inputFieldsOfTheSchema()
            .filter { path in
                let query =
                    "mutation { \(path.mutation)(\(path.argument): {\(path.inputField): \"value\"}) { __typename } }"
                return ModelSecretValueCheck.refusal(query: query, variables: [:], viewer: nil) != nil
            })
    }

    /// Each input field of an input object of an argument of a mutation of the `mcpServers` schema.
    ///
    /// - Returns: The path of each input field.
    /// - Throws: An error of the parse of the SDL.
    static func inputFieldsOfTheSchema() throws -> [SecretArgumentPath] {
        let sdl = try parse(source: MCPServersGraph.sdl)
        let inputs = Dictionary(
            uniqueKeysWithValues: sdl.definitions.compactMap { definition in definition as? InputObjectTypeDefinition }
                .map { input in (input.name.value, input.fields.map(\.name.value)) })
        let mutation = sdl.definitions.compactMap { definition in definition as? ObjectTypeDefinition }
            .filter { object in object.name.value == "Mutation" }
            .flatMap(\.fields)
        return mutation.flatMap { field in
            field.arguments.flatMap { argument in
                inputs[namedType(argument.type), default: []].map { inputField in
                    SecretArgumentPath(
                        endpoint: MCPServersGraph.endpointName, mutation: field.name.value,
                        argument: argument.name.value, inputField: inputField)
                }
            }
        }
    }

    /// A valid input object of an add or an update for each input field that takes no secret value, by
    /// `<mutation>.<input field>`. Each one gives the field with a value, and each other field that the change needs.
    /// The inputs of `trashMCPServer`, `restoreMCPServer` and `emptyTrash` are left out: they hold only ids, and no
    /// such mutation takes a secret value.
    static let validInputs: [String: String] = {
        let github = MCPSecretValueRefusalTests.github.name
        let url = MCPSecretValueRefusalTests.remoteURL
        let remote = "id: \"\(MCPSecretValueRefusalTests.remoteName)\", url: \"\(url)\""
        let plain = "id: \"plain\", command: \"/usr/local/bin/plain-mcp\""
        let setting = "[{name: \"A\", value: \"\(token)\"}]"
        let reference = MCPSecretKey.header("Authorization").keychainReference(server: MCPSecretValueRefusalTests.remoteName)
        let addHeader = "[{name: \"Authorization\", value: \"\(reference)\"}]"
        let githubReference = MCPSecretKey.header("Authorization").keychainReference(server: github)
        let updateHeader = "[{name: \"Authorization\", value: \"\(githubReference)\"}]"
        let add = MCPServersGraph.addServerMutation
        let update = MCPServersGraph.updateServerMutation
        return [
            "\(add).id": "{\(plain)}", "\(add).command": "{\(plain)}", "\(add).url": "{\(remote)}",
            "\(add).args": "{\(plain), args: [\"\(token)\"]}", "\(add).env": "{\(plain), env: \(setting)}",
            "\(add).headers": "{\(remote), headers: \(addHeader)}", "\(add).enabled": "{\(plain), enabled: false}",
            "\(add).tags": "{\(plain), tags: [\"\(token)\"]}",
            "\(update).id": "{id: \"\(github)\"}", "\(update).newName": "{id: \"\(github)\", newName: \"renamed\"}",
            "\(update).command": "{id: \"\(github)\", command: \"/usr/local/bin/other-mcp\"}",
            "\(update).args": "{id: \"\(github)\", args: [\"\(token)\"]}",
            "\(update).env": "{id: \"\(github)\", env: \(setting)}",
            "\(update).url": "{id: \"\(github)\", url: \"\(url)\"}",
            "\(update).headers": "{id: \"\(github)\", url: \"\(url)\", headers: \(updateHeader)}",
            "\(update).enabled": "{id: \"\(github)\", enabled: false}",
            "\(update).addTags": "{id: \"\(github)\", addTags: [\"\(token)\"]}",
            "\(update).removeTags": "{id: \"\(github)\", removeTags: [\"\(token)\"]}",
        ]
    }()

    /// The name of the named type of a type of the SDL.
    ///
    /// - Parameter type: The type.
    /// - Returns: The name.
    static func namedType(_ type: any GraphQL.`Type`) -> String {
        if let nonNull = type as? NonNullType {
            return namedType(nonNull.type)
        }
        if let list = type as? ListType {
            return namedType(list.type)
        }
        return (type as? NamedType)?.name.value ?? ""
    }

    // MARK: - The list

    @Test("the list of the paths equals the paths that the check refuses")
    func theListEqualsWhatTheCheckRefuses() throws {
        #expect(Set(SecretArgumentPaths.paths) == (try Self.refusedPathsOfTheSchema()))
    }

    @Test("the input field names are the input fields of the paths")
    func theNamesAreTheInputFieldsOfThePaths() {
        #expect(SecretArgumentPaths.inputFieldNames == Set(SecretArgumentPaths.paths.map(\.inputField)))
    }

    @Test("the valid inputs cover each input field of an add and an update that takes no secret value")
    func theValidInputsCoverEachOtherInputField() throws {
        let others = try Self.inputFieldsOfTheSchema().filter { path in
            MCPServersGraph.secretValueMutations.contains(path.mutation)
                && !SecretArgumentPaths.inputFieldNames.contains(path.inputField)
        }

        #expect(Set(others.map { path in "\(path.mutation).\(path.inputField)" }) == Set(Self.validInputs.keys))
    }

    @Test(
        "an input field out of the list runs and sends no value of a user-device viewer to the Keychain",
        arguments: validInputs.keys.sorted())
    func noOtherInputFieldSendsAValueToTheKeychain(_ key: String) async throws {
        let setup = try MCPSecretValueRefusalTests.Setup()
        let mutation = String(key.prefix { character in character != "." })
        let query = "mutation { \(mutation)(input: \(try #require(Self.validInputs[key]))) { name } }"

        let answer = try await setup.graph.execute(
            query: query, variables: [:], operationName: nil, viewer: MCPSecretValueRefusalTests.userDeviceViewer)

        #expect(!answer.contains("\"errors\"") && setup.secrets.stored.withLock { $0.isEmpty }, "answer: \(answer)")
    }

    @Test(
        "each path of a secret value sends the value of a user-device viewer to the Keychain",
        arguments: SecretArgumentPaths.paths)
    func eachPathSendsItsValueToTheKeychain(_ path: SecretArgumentPath) async throws {
        let setup = try MCPSecretValueRefusalTests.Setup()

        let answer = try await setup.graph.execute(
            query: Self.document(giving: path), variables: [:], operationName: nil,
            viewer: MCPSecretValueRefusalTests.userDeviceViewer)

        #expect(setup.secrets.stored.withLock { $0.values.contains(Self.token) }, "answer: \(answer)")
    }

    /// A mutation of the `mcpServers` endpoint that gives a secret value at a path: an add of a new server, or an
    /// update of ``MCPSecretValueRefusalTests/github``, with the transport of the input field of the path.
    ///
    /// - Parameter path: The path.
    /// - Returns: The document.
    static func document(giving path: SecretArgumentPath) -> String {
        let id =
            path.mutation == MCPServersGraph.addServerMutation
            ? MCPSecretValueRefusalTests.remoteName : MCPSecretValueRefusalTests.github.name
        let transport =
            path.inputField == MCPServersGraph.headerSecretsField
            ? "url: \"\(MCPSecretValueRefusalTests.remoteURL)\"" : "command: \"/usr/local/bin/plain-mcp\""
        return "mutation { \(path.mutation)(\(path.argument): {id: \"\(id)\", \(transport), "
            + "\(path.inputField): \(secretSettingsLiteral)}) { name } }"
    }

    // MARK: - A document

    @Test("redact replaces a secret literal of a document with the mark and keeps each other text")
    func redactReplacesALiteral() {
        let input = "{id: \"sërver\", url: \"https://example.com/mcp\", headerSecrets: \(Self.secretSettingsLiteral)}"
        let kept = "{id: \"sërver\", url: \"https://example.com/mcp\", headerSecrets: \(Self.markLiteral)}"

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: Self.addDocument(input)))

        #expect(redacted.query == Self.addDocument(kept))
    }

    @Test("redact replaces a secret literal of a nested list of a document")
    func redactReplacesALiteralInANestedList() {
        let query = "mutation { a: addMCPServer(input: [[{id: \"r\", envSecrets: \(Self.secretSettingsLiteral)}]]) }"

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query))

        #expect(!redacted.query.contains(Self.token), "query: \(redacted.query)")
    }

    @Test("redact replaces a secret literal of a directive argument")
    func redactReplacesADirectiveArgument() {
        let query = "mutation { addMCPServer(input: {id: \"r\"}) @skip(if: {headerSecrets: "
            + "\(Self.secretSettingsLiteral)}) { name } }"

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query))

        #expect(!redacted.query.contains(Self.token), "query: \(redacted.query)")
    }

    @Test("redact replaces the default of a variable that a secret field names")
    func redactReplacesTheDefaultOfAVariable() {
        let query = "mutation($s: [MCPServerSettingInput!] = \(Self.secretSettingsLiteral)) "
            + "{ addMCPServer(input: {id: \"r\", headerSecrets: $s}) { name } }"

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query))

        #expect(!redacted.query.contains(Self.token), "query: \(redacted.query)")
    }

    @Test("redact replaces each variable that a secret field names")
    func redactReplacesANamedVariable() {
        let query = "mutation($s: [MCPServerSettingInput!]) { addMCPServer(input: {id: \"r\", headerSecrets: $s}) "
            + "{ name } }"

        let arguments = GraphQLArguments(query: query, variables: ["s": Self.secretSettings])

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(redacted.variables == ["s": .string(SecretArgumentPaths.mark)])
    }

    @Test("redact replaces a document that does not parse and names a secret field")
    func redactReplacesADocumentThatDoesNotParse() {
        let query = String(Self.addDocument("{id: \"r\", headerSecrets: \(Self.secretSettingsLiteral)}").dropLast())

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query))

        #expect(redacted.query == SecretArgumentPaths.mark)
    }

    @Test("redact replaces each variable of a document that does not parse and names a secret field")
    func redactReplacesTheVariablesOfADocumentThatDoesNotParse() {
        let query = "mutation($s: [MCPServerSettingInput!]) { addMCPServer(input: {headerSecrets: $s}"

        let arguments = GraphQLArguments(query: query, variables: ["s": Self.secretSettings])

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(!"\(redacted.variables)".contains(Self.token), "variables: \(redacted.variables)")
    }

    @Test("redact keeps a call with no secret value")
    func redactKeepsACallWithNoSecretValue() {
        let query = Self.addDocument("{id: \"r\", url: \"https://example.com/mcp\", headerSecrets: null}")
        let variables: [String: Map] = ["other": ["id": "r", "headerSecrets": []]]

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query, variables: variables))

        // The arguments keep the keys of each object in sorted order, so the expected values take the same form.
        let expected = GraphQLArguments(query: query, variables: variables).variables
        #expect(redacted.query == query && redacted.variables == expected)
    }

    @Test(
        "redact replaces a secret literal in each form of a document",
        arguments: [
            addDocument("{headerSecrets: [{name: \"A\", value: \"\"\"\(token)\"\"\"}]}"),
            addDocument("{headerSecrets: [ # a comment\n {name: \"A\", value: \"\(token)\"}]}"),
            "mutation { ...F } fragment F on Mutation { addMCPServer(input: {headerSecrets: "
                + "\(secretSettingsLiteral)}) { name } }",
            "mutation { ... on Mutation { addMCPServer(input: {headerSecrets: \(secretSettingsLiteral)}) { name } } }",
            "mutation A { addMCPServer(input: {id: \"a\"}) { name } } "
                + addDocument("{headerSecrets: \(secretSettingsLiteral)}").replacingOccurrences(
                    of: "mutation", with: "mutation B"),
            addDocument("{headerSecrets: {name: \"A\", value: \"\(token)\"}}"),
            "mutation A($s: [MCPServerSettingInput!] = \(secretSettingsLiteral)) { addMCPServer(input: {id: \"a\"}) "
                + "{ name } } mutation B($s: [MCPServerSettingInput!]) { addMCPServer(input: {headerSecrets: $s}) "
                + "{ name } }",
            "scalar S @d(a: {headerSecrets: \(secretSettingsLiteral)})",
        ])
    func redactReplacesEachFormOfALiteral(_ query: String) {
        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query))

        #expect(!redacted.query.contains(Self.token), "query: \(redacted.query)")
    }

    @Test("redact replaces a secret scalar literal of each kind", arguments: ["987654321", "SECRET_ENUM", "true"])
    func redactReplacesAScalarLiteral(_ literal: String) {
        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: Self.addDocument("{envSecrets: \(literal)}")))

        #expect(redacted.query == Self.addDocument("{envSecrets: \(Self.markLiteral)}"))
    }

    @Test("redact replaces two secret literals with multi-byte text between them")
    func redactReplacesTwoLiteralsAroundMultiByteText() {
        let secret = Self.secretSettingsLiteral
        let input = "{headerSecrets: \(secret), id: \"ü日本\", envSecrets: \(secret)}"
        let kept = "{headerSecrets: \(Self.markLiteral), id: \"ü日本\", envSecrets: \(Self.markLiteral)}"

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: Self.addDocument(input)))

        #expect(redacted.query == Self.addDocument(kept))
    }

    @Test("redact replaces each text of the arguments when it fails closed")
    func redactReplacesEachTextWhenItFailsClosed() {
        let query = String(Self.addDocument("{headerSecrets: \(Self.secretSettingsLiteral)}").dropLast())
        let arguments = GraphQLArguments(query: query, variables: ["s": "text", "n": 5], operationName: "name")
        let mark = Map.string(SecretArgumentPaths.mark)

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(redacted.variables == ["s": mark, "n": mark] && redacted.operationName == SecretArgumentPaths.mark)
    }

    @Test("the check refuses a document with a type definition that names a secret field")
    func theCheckRefusesATypeDefinition() {
        let query = "scalar S @d(a: {headerSecrets: \(Self.secretSettingsLiteral)})"

        #expect(ModelSecretValueCheck.refusal(query: query, variables: [:], viewer: nil) != nil)
    }

    // MARK: - Variables

    @Test("redact replaces a secret value of the variables and keeps each other value")
    func redactReplacesAVariableValue() {
        let variables: [String: Map] = [
            "input": ["id": "r", "url": "https://example.com/mcp", "headerSecrets": Self.secretSettings]
        ]
        let kept: [String: Map] = [
            "input": ["id": "r", "url": "https://example.com/mcp", "headerSecrets": .string(SecretArgumentPaths.mark)]
        ]

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: Self.inputDocument, variables: variables))

        #expect(redacted.variables == GraphQLArguments(query: Self.inputDocument, variables: kept).variables)
    }

    @Test("redact replaces a secret value in nested lists of the variables")
    func redactReplacesAValueInNestedLists() {
        let variables: [String: Map] = ["inputs": [[["id": "r", "envSecrets": Self.secretSettings]]]]

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: Self.inputDocument, variables: variables))

        let kept: [String: Map] = ["inputs": [[["id": "r", "envSecrets": .string(SecretArgumentPaths.mark)]]]]
        #expect(redacted.variables == GraphQLArguments(query: Self.inputDocument, variables: kept).variables)
    }

    // MARK: - A JSON object

    @Test("redact replaces the secret values of the arguments of the graphql tool with variables as JSON text")
    func redactReplacesTheValuesOfToolArguments() {
        let arguments: Map = [
            "query": .string(Self.inputDocument),
            "variables": .string("{\"input\": {\"id\": \"r\", \"headerSecrets\": [{\"value\": \"\(Self.token)\"}]}}"),
        ]

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(!"\(redacted)".contains(Self.token), "arguments: \(redacted)")
    }

    @Test("redact keeps the document of the arguments of the graphql tool")
    func redactKeepsTheDocumentOfToolArguments() {
        let arguments: Map = [
            "query": .string(Self.inputDocument), "variables": ["input": ["headerSecrets": Self.secretSettings]],
        ]

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(redacted["query"] == .string(Self.inputDocument))
    }

    @Test("redact replaces a secret literal of a document in a JSON object")
    func redactReplacesALiteralInAJSONObject() {
        let document = Self.addDocument("{id: \"r\", envSecrets: \(Self.secretSettingsLiteral)}")
        let arguments: Map = ["query": .string(document)]

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(!"\(redacted)".contains(Self.token), "arguments: \(redacted)")
    }

    @Test("redact replaces the secret values of variables as JSON text in a Markdown fence")
    func redactReplacesFencedVariables() {
        let query = "mutation($v: String!) { addMCPServer(input: {id: \"r\", "
            + "headerSecrets: [{name: \"A\", value: $v}]}) { name } }"
        let arguments: Map = ["query": .string(query), "variables": .string("```json\n{\"v\": \"\(Self.token)\"}\n```")]

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(!"\(redacted)".contains(Self.token), "arguments: \(redacted)")
    }

    @Test(
        "redact replaces a variable that a secret field names in a variables text that it cannot read",
        arguments: ["\u{00A0}{\"v\": \"\(token)\"}", "\n{\"v\": \"\(token)\"}", "{v: \"\(token)\"}"])
    func redactFailsClosedForAnUnreadVariablesText(_ variables: String) {
        let query = "mutation($v: String!) { addMCPServer(input: {id: \"r\", "
            + "headerSecrets: [{name: \"A\", value: $v}]}) { name } }"
        let arguments: Map = ["query": .string(query), "variables": .string(variables)]

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(!"\(redacted)".contains(Self.token), "arguments: \(redacted)")
    }

    @Test("redact keeps a JSON text with no secret value as it is")
    func redactKeepsAJSONText() {
        let text = "{\"id\":   \"r\",  \"enabled\": true}"

        #expect(SecretArgumentPaths.redact(.string(text)) == .string(text))
    }

    @Test("redact replaces a runCode snippet that names a secret field")
    func redactReplacesASnippet() {
        let document = Self.addDocument("{headerSecrets: \(Self.secretSettingsLiteral)}")
        let code = "return await tools.graphql(`\(document)`);"

        let redacted = SecretArgumentPaths.redact(["code": .string(code)])

        #expect(redacted == ["code": .string(SecretArgumentPaths.mark)])
    }

    @Test("redact replaces a secret field of the arguments of a tool and keeps each other field")
    func redactReplacesAToolField() {
        let arguments: Map = ["op": "add mcp server", "id": "r", "headerSecrets": Self.secretSettings]

        let redacted = SecretArgumentPaths.redact(arguments)

        #expect(redacted == ["op": "add mcp server", "id": "r", "headerSecrets": .string(SecretArgumentPaths.mark)])
    }

    // MARK: - The refusals of this line

    @Test(
        "redact replaces the secret value of each change that the doors refuse",
        arguments: MCPSecretValueRefusalTests.Change.allCases)
    func redactReplacesTheValueOfEachRefusedChange(_ change: MCPSecretValueRefusalTests.Change) {
        let documents = [change.endpointDocument, change.composedDocument]

        let redacted = documents.map { query in
            SecretArgumentPaths.redact(GraphQLArguments(query: query, variables: change.variables))
        }

        #expect(
            redacted.allSatisfy { call in !"\(call.query) \(call.variables)".contains(Self.token) },
            "redacted: \(redacted.map { call in "\(call.query) \(call.variables)" })")
    }

    @Test(
        "redact reads a field name with one wrong letter, as the doors of this line do",
        arguments: [
            ["headerSecrts": secretSettings],
            ["query": .string(addDocument("{headerSecrts: \(secretSettingsLiteral)}"))],
            ["query": .string(String(addDocument("{headerSecrts: \(secretSettingsLiteral)}").dropLast()))],
            ["code": .string("const input = { envSecrts: \"\(token)\" };")],
        ] as [Map])
    func redactReadsAWrongLetter(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redaction: \(redaction)")
    }

    @Test("redact reads the arguments of a field check as one JSON text")
    func redactReadsTheArgumentsOfAFieldCheck() {
        let text = "{\"input\": {\"id\": \"r\", \"headerSecrets\": [{\"name\": \"A\", \"value\": \"\(Self.token)\"}]}}"

        let redaction = SecretArgumentPaths.redaction(of: .string(text))

        #expect(!"\(redaction.value)".contains(Self.token) && !redaction.hidesText, "redaction: \(redaction)")
    }

    @Test(
        "redact replaces a text that it cannot read and that the doors of this line read as a secret value",
        arguments: [
            ["query": .string("mutation { addMCPServer(input: {id: \"x\", HeaderSecrets,: [{value: \"\(token)\"}]")],
            ["query": .string("mutation { addMCPServer(input: {header_secrets #c\n : [{value: \"\(token)\"}]")],
            ["command": .string("add --header-secrets 'Authorization: \(token)'")],
            ["code": .string("const input = {[\"header_secrets\"]: [{value: \"\(token)\"}]}")],
            ["code": .string("JSON.parse(\"{\\\"header_secrets\\\":[{\\\"value\\\":\\\"\(token)\\\"}]}\")")],
            ["code": .string("input[\"HeaderSecrets\"] ??= [{name: \"A\", value: \"\(token)\"}]")],
            ["command": .string("$header_secrets=\(token)")],
        ] as [Map])
    func redactReadsWhatTheDoorsRead(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redaction: \(redaction)")
    }

    @Test(
        "redact replaces a secret value that is an argument of a field or of a directive with no input object",
        arguments: [
            ["query": .string("mutation { addMCPServer(id: \"x\", headerSecrets: \(secretSettingsLiteral)) { name } }")],
            ["query": .string("{ cursor @d(envSecret: \"\(token)\") }")],
            ["query": .string("{ ...F } fragment F on Query { cursor(header_secrets: \"\(token)\") }")],
            [
                "query": "mutation($h: [MCPServerSettingInput!]) { addMCPServer(headerSecrets: $h) { name } }",
                "variables": ["h": secretSettings],
            ],
            [
                "query": .string(
                    "mutation($h: String = \"\(token)\") { addMCPServer(headerSecrets: $h) { name } }")
            ],
        ] as [Map])
    func redactReplacesASecretArgument(_ value: Map) {
        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redaction: \(redaction)")
    }

    @Test("redact keeps the rest of a document with a secret argument")
    func redactKeepsTheRestOfADocumentWithASecretArgument() {
        let query = "mutation { addMCPServer(id: \"x\", headerSecrets: \"\(Self.token)\") { name } }"
        let kept = "mutation { addMCPServer(id: \"x\", headerSecrets: \(Self.markLiteral)) { name } }"

        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query))

        #expect(redacted.query == kept)
    }

    // MARK: - A text that cannot be read

    @Test(
        "redact replaces a text that cannot be read and names a secret field in each key form",
        arguments: SecretKeyForms.texts)
    func redactReadsEachKeyForm(_ code: String) {
        let redaction = SecretArgumentPaths.redaction(of: ["code": .string(code)])

        #expect(redaction.value == ["code": .string(SecretArgumentPaths.mark)] && redaction.hidesText)
    }

    /// A document that puts the variable `$h` in a place of a secret value.
    static let secretVariableDocument = "mutation($h: String) { mcpServers { add(headerSecrets: $h) { id } } }"

    @Test(
        "redact hides variables that are no JSON object, when a document puts a variable in a secret place",
        arguments: [
            .string("h = \(token)"), .array([.string(token)]), .string("[\"\(token)\"]"),
        ] as [Map])
    func redactHidesUnreadVariables(_ variables: Map) {
        let value: Map = ["query": .string(Self.secretVariableDocument), "variables": variables]

        let redaction = SecretArgumentPaths.redaction(of: value)

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redaction: \(redaction)")
    }

    @Test(
        "redact replaces a text whose name has a shell reference between its two words",
        arguments: [
            "const e = \"\"; const input = {[`header${e}Secrets`]: [{value: \"\(token)\"}]}",
            "header $x secrets: \(token)",
        ])
    func redactReadsANameAroundAReference(_ code: String) {
        let redaction = SecretArgumentPaths.redaction(of: ["code": .string(code)])

        #expect(redaction.value == ["code": .string(SecretArgumentPaths.mark)] && redaction.hidesText)
    }
}
