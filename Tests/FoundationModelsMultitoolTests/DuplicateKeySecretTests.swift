// `DuplicateKeySecretTests` — a JSON object that gives one key two times cannot
// hide a secret value (card ^k8265b2).
//
// Each decoder of JSON here keeps the FIRST of the two values. A reader of the
// text, for example a log or a rule of a host, sees both. So a text such as
// `{"headerSecrets":null,"headerSecrets":"…"}` gave no secret value to the
// redaction and to the refusal, which both left the text as it was.
//
// Thus a JSON text with such a key is not read: each door that gets the text
// refuses it with a code, and the redaction hides the whole text (fail
// closed). A GraphQL document with one name two times is different: the
// redaction and the check read each value of it, and the validation of the
// engine refuses it. The cases of the documents guard that.
//
// The fixtures are those of `MCPSecretValueRefusalTests`. No case reads a
// clock or waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests that a JSON object or a document with one name two times hides no secret value.
@Suite("DuplicateKeySecretTests")
struct DuplicateKeySecretTests {

    // MARK: - Fixtures

    /// The fixtures of the refusal of a secret value.
    typealias Fixtures = MCPSecretValueRefusalTests

    /// The secret value.
    static let token = Fixtures.token

    /// A second secret value, for the cases that give two.
    static let otherToken = "0ther-s3cr3t-value"

    /// The code of the refusal of a JSON text with a duplicate key.
    static let duplicateCode = "DUPLICATE_KEY"

    /// The members of an input object of an add of an http server, with no secret.
    private static let head = "\"id\":\"remote\",\"url\":\"\(Fixtures.remoteURL)\""

    /// The JSON list of one secret setting.
    private static let secret = "[{\"name\":\"Authorization\",\"value\":\"\(token)\"}]"

    /// An input object with no secret.
    private static let plain = "{\(head)}"

    /// An input object with a secret.
    private static let withSecret = "{\(head),\"headerSecrets\":\(secret)}"

    /// A document whose add takes its input in the variable `$input`.
    private static let document =
        "mutation($input: AddMCPServerInput!) { mcpServers { add(input: $input) { name } } }"

    /// The JSON texts of the variables of ``document`` that give one key two times: the key of the secret, with each
    /// order and with an escape, and the parent key.
    static let objectTexts: [String] = [
        "{\"input\":{\(head),\"headerSecrets\":\(secret),\"headerSecrets\":null}}",
        "{\"input\":{\(head),\"headerSecrets\":null,\"headerSecrets\":\(secret)}}",
        "{\"input\":{\(head),\"header\\u0053ecrets\":null,\"headerSecrets\":\(secret)}}",
        "{\"input\":{\(head),\"header\\u0053ecrets\":\(secret),\"headerSecrets\":null}}",
        "{\"input\":\(withSecret),\"input\":\(plain)}",
        "{\"input\":\(plain),\"input\":\(withSecret)}",
    ]

    /// ``objectTexts``, and each of them in a Markdown code fence.
    static let variableTexts: [String] = objectTexts + objectTexts.map { text in "```json\n\(text)\n```" }

    /// The raw arguments of the `graphql` tool that give one key two times: two `variables` keys in both orders,
    /// and the variables of ``variableTexts`` as an object and as a text.
    static let rawArgumentTexts: [String] = {
        let arguments = { (members: String) in "{\"query\":\(literal(document)),\(members)}" }
        let variables = { (input: String) in "\"variables\":{\"input\":\(input)}" }
        return [
            arguments("\(variables(withSecret)),\(variables(plain))"),
            arguments("\(variables(plain)),\(variables(withSecret))"),
        ] + objectTexts.map { text in arguments("\"variables\":\(text)") }
            + variableTexts.map { text in arguments("\"variables\":\(literal(text))") }
    }()

    /// A text as a JSON string literal, which is a JavaScript string literal too.
    ///
    /// - Parameter text: The text.
    /// - Returns: The literal.
    static func literal(_ text: String) -> String {
        String(decoding: (try? JSONEncoder().encode(text)) ?? Data(), as: UTF8.self)
    }

    /// The arguments of the `graphql` tool with ``document`` and a variables text.
    ///
    /// - Parameter variables: The text.
    /// - Returns: The arguments.
    private static func content(variables: String) -> GeneratedContent {
        GeneratedContent(
            properties: ["query": document, "variables": variables] as KeyValuePairs<String, any ConvertibleToGeneratedContent>)
    }

    // MARK: - The redaction

    @Test("the redaction hides the whole of raw arguments with a duplicate key", arguments: rawArgumentTexts)
    func theRedactionHidesTheArguments(_ text: String) {
        let redaction = SecretArgumentPaths.redaction(of: .string(text))

        #expect(redaction == SecretRedaction(value: .string(SecretArgumentPaths.mark), hidesText: true))
    }

    @Test("the redaction hides a variables text with a duplicate key", arguments: variableTexts)
    func theRedactionHidesTheVariablesText(_ text: String) {
        let redaction = SecretArgumentPaths.redaction(of: ["query": .string(Self.document), "variables": .string(text)])

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redacted: \(redaction.value)")
    }

    @Test("the arguments of an inner call with a duplicate key are hidden", arguments: rawArgumentTexts)
    func theInnerCallArgumentsAreHidden(_ text: String) {
        let redaction = SecretArgumentPaths.redaction(ofJSONText: text)

        #expect(!redaction.text.contains(Self.token) && redaction.hidesText, "redacted: \(redaction.text)")
    }

    @Test("the arguments of a built-in verb with a duplicate key are hidden")
    func theBuiltInArgumentsAreHidden() {
        let redaction = SecretArgumentPaths.markingSecretKeys(
            ofBuiltInArguments: "{\"headerSecrets\":null,\"headerSecrets\":\"\(Self.token)\"}")

        #expect(!redaction.text.contains(Self.token) && redaction.hidesText, "redacted: \(redaction.text)")
    }

    @Test("a text in the arguments of a built-in verb stays, also when it holds JSON with a duplicate key")
    func aBuiltInTextStays() {
        let text = "{\"content\":\(Self.literal("{\"a\":1,\"a\":2}"))}"

        let redaction = SecretArgumentPaths.markingSecretKeys(ofBuiltInArguments: text)

        #expect(redaction.text == text && !redaction.hidesText)
    }

    /// JSON texts with one key in more than one object, and with the key as a value: no object gives a key two times.
    static let textsWithNoDuplicate: [String] = [
        "{\"a\":{\"a\":1},\"b\":{\"a\":2}}",
        "[{\"a\":1},{\"a\":2}]",
        "{\"a\":[\"b\",\"b\"],\"b\":\"a\"}",
        "{\"a\":\"\\\"a\\\":1\",\"b\":2}",
        "{\"a\\\\\":1,\"a\":2}",
        "{ const a = x ? \"k\" : \"y\"; const b = z ? \"k\" : \"w\"; return a + b }",
    ]

    @Test("the redaction keeps a JSON text with no duplicate key", arguments: textsWithNoDuplicate)
    func aTextWithNoDuplicateStays(_ text: String) {
        let redaction = SecretArgumentPaths.redaction(of: .string(text))

        #expect(redaction == SecretRedaction(value: .string(text), hidesText: false))
    }

    /// Texts that are not strict JSON, with the key of the secret two times. A decoder can take some of them.
    static let looseTexts: [String] = {
        let first = "\"headerSecrets\":null"
        let second = "\"headerSecrets\":\"\(token)\""
        return [
            "{\(first),\(second),}",
            "{\(first),\(second)",
            "{\(first),\(second)} x",
            "{\(first),/* c */\(second)}",
            "{\(first),// c\n\(second)}",
            "{\"headerSecrets\"/* c */:null,\(second)}",
            "{\"headerSecrets\"\u{0C}:null,\(second)}",
            "{\"headerSecrets\"\u{A0}:null,\(second)}",
            "{\(first)],\(second)}",
            "{\(first) \(second)}",
            "{\(first),\u{A0}\(second)}",
            "{\(first),\u{FEFF}\(second)}",
            "{\(first),\u{2028}\(second)}",
            "\u{FEFF}{\(first),\(second)}",
            "{headerSecrets:null,headerSecrets:\"\(token)\"}",
            "{'headerSecrets':null,'headerSecrets':'\(token)'}",
        ]
    }()

    @Test("the check refuses each text with a duplicate key that a decoder reads", arguments: looseTexts)
    func aLooseTextThatADecoderReadsIsRefused(_ text: String) {
        let decodes = (try? GeneratedContent(json: text)) != nil || (try? Map.decodingJSON(Data(text.utf8))) != nil

        #expect(!decodes || JSONTextCheck.refusal(ofJSONText: text) != nil)
    }

    @Test("the redaction never keeps the secret of a text that is not strict JSON", arguments: looseTexts)
    func aLooseTextHidesTheSecret(_ text: String) {
        let redaction = SecretArgumentPaths.redaction(of: .string(text))

        #expect(!"\(redaction.value)".contains(Self.token), "redacted: \(redaction.value)")
    }

    /// The characters that a reader of a `variables` text skips before it: a byte order mark and a zero width space.
    static let skippedCharacters = ["\u{FEFF}", "\u{200B}"]

    @Test(
        "the redaction hides a variables text with a duplicate key after a character that a reader skips",
        arguments: skippedCharacters)
    func aSkippedCharacterHidesNothing(_ character: String) {
        let query =
            "mutation($v: [MCPServerSettingInput!]) "
            + "{ addMCPServer(input: {id: \"remote\", headerSecrets: $v}) { name } }"
        let variables = "\(character){\"v\":null,\"v\":\"\(Self.token)\"}"

        let redaction = SecretArgumentPaths.redaction(of: ["query": .string(query), "variables": .string(variables)])

        #expect(!"\(redaction.value)".contains(Self.token) && redaction.hidesText, "redacted: \(redaction.value)")
    }

    // MARK: - The other JSON texts of a model

    @Test("the shell refuses an environment that gives a key two times")
    func theEnvironmentIsRefused() {
        let parsed = Execute.parsedEnvironment("{\"PATH\":\"/usr/bin\",\"PATH\":\"/tmp\"}")

        guard case .invalid(let message) = parsed else {
            Issue.record("parsed: \(parsed)")
            return
        }
        #expect(message.contains("one key two times"), "message: \(message)")
    }

    @Test("a form question refuses a schema that gives a key two times")
    func theRequestedSchemaIsRefused() {
        #expect(throws: ElicitationArgumentError.self) {
            try ElicitationLimits.requestedSchema("{\"type\":\"object\",\"properties\":{},\"properties\":{}}")
        }
    }

    @Test("the arguments of a GraphQL tool with two query keys have the unknown facts")
    func twoQueryKeysHaveTheUnknownFacts() throws {
        let tool = try Fixtures.Setup().graphQLToolOfTheCase()
        let arguments = "{\"query\":\"{ __typename }\",\"query\":\"mutation { emptyTrash { __typename } }\"}"

        #expect(InnerCallFacts.facts(of: tool, argumentsJSON: arguments) == InnerCallFacts.unknown)
    }

    @Test("the graphql tool names the zero byte of a variables text")
    func theRefusalNamesTheZeroByte() async throws {
        let setup = try Fixtures.Setup()

        let tool = try setup.graphQLToolOfTheCase()
        let answer = "\(try await ToolInvoker.answer(tool, content: Self.content(variables: "{\"a\":1}\u{0}")))"

        #expect(answer.contains("DOCUMENT_LIMIT") && answer.contains("zero byte"), "answer: \(answer)")
    }

    // MARK: - The public check

    @Test("the check of a JSON text gives DUPLICATE_KEY for an object with a key two times", arguments: variableTexts)
    func theCheckRefusesADuplicateKey(_ text: String) {
        #expect(JSONTextCheck.refusal(ofJSONText: text)?.code == Self.duplicateCode)
    }

    @Test("the check of a JSON text takes a text with no duplicate key", arguments: textsWithNoDuplicate)
    func theCheckTakesATextWithNoDuplicate(_ text: String) {
        #expect(JSONTextCheck.refusal(ofJSONText: text) == nil)
    }

    @Test(
        "the check of a JSON text refuses a key that follows another byte than a ?",
        arguments: ["{\"a\":null \"a\":1}", "{\"a\":null,\u{A0}\"a\":1}"])
    func aKeyAfterAnotherByteCounts(_ text: String) {
        #expect(JSONTextCheck.refusal(ofJSONText: text) == .duplicateKey)
    }

    @Test(
        "the check of a JSON text refuses a text that is too deep or has a zero byte",
        arguments: [String(repeating: "[", count: 31) + String(repeating: "]", count: 31), "{\"a\":\"\u{0}\"}"])
    func theCheckRefusesATextOverALimit(_ text: String) {
        #expect(JSONTextCheck.refusal(ofJSONText: text) == .overLimit)
    }

    // MARK: - The doors

    @Test("the graphql tool refuses a variables text with a duplicate key, and stores nothing",
        arguments: variableTexts)
    func theGraphQLToolRefuses(_ text: String) async throws {
        let setup = try Fixtures.Setup()

        let answer = try await KeepingNoticeSink.withSession { _ in
            let tool = try setup.graphQLToolOfTheCase()
            return "\(try await ToolInvoker.answer(tool, content: Self.content(variables: text)))"
        }

        #expect(answer.contains(Self.duplicateCode) && !answer.contains(Self.token), "answer: \(answer)")
        #expect(try await setup.servers() == [Fixtures.github] && setup.keychain.isEmpty)
    }

    @Test("tools.graphql refuses a variables text with a duplicate key, and stores nothing", arguments: variableTexts)
    func theBindingRefuses(_ text: String) async throws {
        let setup = try Fixtures.Setup()
        let code =
            "try { return await tools.graphql(\(Self.literal(Self.document)), \(Self.literal(text))); } "
            + "catch (error) { return String(error); }"

        let answer = try await KeepingNoticeSink.withSession { _ in
            try await setup.mounted(MultiTool.self).call(arguments: RunCodeArguments(code: code))
        }

        #expect(answer.contains(Self.duplicateCode) && !answer.contains(Self.token), "answer: \(answer)")
        #expect(try await setup.servers() == [Fixtures.github] && setup.keychain.isEmpty)
    }

    @Test("the mcpServers tool refuses a JSON text with a duplicate key", arguments: objectTexts)
    func theMCPServersToolRefuses(_ text: String) {
        let arguments = GeneratedContent(
            properties: ["op": "list servers", "extra": text] as KeyValuePairs<String, any ConvertibleToGeneratedContent>)

        #expect(ModelSecretValueCheck.givesSecretValue(toolArguments: arguments))
    }

    // MARK: - The field check of the host

    /// A check of the host that records the arguments that it receives, and allows each field.
    private final class ArgumentsRecordingCheck: GraphQLFieldCheck {
        /// The arguments of each field.
        let seen = Mutex<[String]>([])

        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            seen.withLock { $0.append(contentsOf: work.argumentTexts) }
            return nil
        }

        func checkUnresolved(_ work: GraphQLUnresolvedFieldWork) async -> GraphQLFieldDenial? {
            seen.withLock { $0.append(work.argumentsJSON) }
            return nil
        }
    }

    /// The work of a field whose arguments give the key of the secret two times.
    ///
    /// - Parameter viewer: The client of the call, or `nil` for a model.
    /// - Returns: The work.
    private static func fieldWork(viewer: GraphQLViewer?) -> GraphQLUnresolvedFieldWork {
        GraphQLUnresolvedFieldWork(
            endpoint: MCPServersGraph.endpointName, field: MCPServersGraph.addServerMutation,
            argumentsJSON: objectTexts[1], viewer: viewer)
    }

    @Test("the field check wrapper refuses a model whose arguments give a key two times")
    func theWrapperRefusesAModel() async {
        let host = ArgumentsRecordingCheck()

        let denial = await SecretFreeArgumentsCheck(hostCheck: host).checkUnresolved(Self.fieldWork(viewer: nil))

        #expect(denial?.code == Fixtures.refusalCode && host.seen.withLock { $0 }.isEmpty)
    }

    @Test("the field check of the host gets no secret of arguments that give a key two times")
    func theHostCheckGetsNoSecret() async {
        let host = ArgumentsRecordingCheck()

        _ = await SecretFreeArgumentsCheck(hostCheck: host).checkUnresolved(
            Self.fieldWork(viewer: MCPSecretValueViewerTrustTests.userDeviceViewer))

        let seen = host.seen.withLock { $0 }
        #expect(seen.count == 1 && !seen.joined().contains(Self.token), "seen: \(seen)")
    }

    // MARK: - A document

    /// Documents that give one name two times, each time with a secret value.
    static let documents: [String] = {
        let settings = { (value: String) in "[{name: \"Authorization\", value: \"\(value)\"}]" }
        let (first, second) = (settings(token), settings(otherToken))
        let head = "id: \"remote\", url: \"\(Fixtures.remoteURL)\""
        let add = { (arguments: String) in "mutation { addMCPServer(\(arguments)) { name } }" }
        return [
            add("input: {\(head), headerSecrets: \(first), headerSecrets: \(second)}"),
            add("input: {\(head), headerSecrets: \(first)}, input: {\(head), headerSecrets: \(second)}"),
            "mutation($v: [MCPServerSettingInput!] = \(first), $v: [MCPServerSettingInput!] = \(second)) "
                + "{ addMCPServer(input: {\(head), headerSecrets: $v}) { name } }",
        ]
    }()

    @Test("the redaction marks both values of a name that a document gives two times", arguments: documents)
    func theRedactionMarksBothValues(_ query: String) {
        let redacted = SecretArgumentPaths.redact(GraphQLArguments(query: query)).query

        #expect(!redacted.contains(Self.token) && !redacted.contains(Self.otherToken), "redacted: \(redacted)")
    }

    @Test("a model's document with a name two times gets SECRET_VALUE_REFUSED", arguments: documents)
    func aModelsDocumentIsRefused(_ query: String) {
        #expect(ModelSecretValueCheck.refusal(query: query, variables: [:], viewer: nil) != nil)
    }

    @Test("the validation refuses a document of a person with a name two times, and stores nothing",
        arguments: documents)
    func aPersonsDocumentStoresNothing(_ query: String) async throws {
        let setup = try Fixtures.Setup()

        let answer = try await setup.graph.execute(
            query: query, variables: [:], operationName: nil,
            viewer: MCPSecretValueViewerTrustTests.userDeviceViewer)

        #expect(answer.contains("GRAPHQL_VALIDATION_FAILED"), "answer: \(answer)")
        #expect(try await setup.servers() == [Fixtures.github] && setup.keychain.isEmpty)
    }
}

extension MCPSecretValueRefusalTests.Setup {
    /// The `graphql` tool of the session of a case.
    ///
    /// - Returns: The tool.
    /// - Throws: When the session has no such tool.
    func graphQLToolOfTheCase() throws -> UnifiedGraphQLTool {
        try mounted(UnifiedGraphQLTool.self)
    }
}
