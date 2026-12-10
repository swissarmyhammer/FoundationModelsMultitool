import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import FoundationModelsRouter
import Operations
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the `ask` tool: the six operations that ask the user a
/// question, the one answer form `{ action, content, reason }`, the mount
/// through `MultiTool.Builder.withAsk(_:)`, the search words, the hint of a
/// headless run, a headless session that asks no one, and the absence of the
/// removed `elicit` global.
///
/// Most questions go through the real path: a `runCode` snippet calls
/// `tools.ask.<verb>`, the verb goes to `ToolContext.elicit` of a stub run,
/// and a scripted sink answers. A direct call goes to
/// `AskTool.call(arguments:)` under a bound context whose sink answers. The
/// verb names come from the model name of each operation
/// (`ModelOperationName` of Extras), and no test writes them.
@Suite("AskToolTests", .ownsTemporaryDirectories)
struct AskToolTests {
    // MARK: - Each operation: accept

    /// Each operation sends its form, and an accept gives the content of the
    /// operation. The order is fixed: the snippet asks, the sink answers, and
    /// the snippet returns what it got.
    @Test("each ask operation sends its form, and an accept gives its content", arguments: askRoundTrips)
    func eachOperationSendsItsFormAndGivesItsContent(roundTrip: AskRoundTrip) async throws {
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .accept(content: roundTrip.answer)) { sink in
                let answer = try await askAnswer(of: roundTrip.call, under: stub.context)

                #expect(answer == AskAnswerProbe(action: "accept", content: roundTrip.content, reason: nil))
                let request = try #require(await sink.observedRequest)
                #expect(request.mode == .form)
                #expect(request.message == askMessage)
                #expect(request.requestedSchema == roundTrip.schema)
            }
        }
    }

    // MARK: - Each operation: decline and cancel

    /// The sink declines or cancels each operation with a reason. Each
    /// operation gives that reason, with `null` content.
    @Test(
        "each ask operation gives the reason of a decline or a cancel, and null content",
        arguments: [
            ElicitationResponse.decline(reason: "not now"),
            ElicitationResponse.cancel(reason: "run cancelled"),
        ]
    )
    func eachOperationGivesTheReasonOfADeclineOrACancel(response: FoundationModelsExtras.ElicitationResponse) async throws {
        for call in askCalls {
            // No folder: the ask tool has no root folder.
            try await withStubRun(workingDirectory: nil) { stub in
                try await withScriptedElicitationSink(run: stub, answering: response) { _ in
                    let answer = try await askAnswer(of: call, under: stub.context)

                    #expect(
                        answer
                            == AskAnswerProbe(action: response.action.rawValue, content: "null", reason: response.reason),
                        "the call was: \(call)")
                }
            }
        }
    }

    /// An answer always has the three keys, also on an accept with a `null`
    /// reason.
    @Test("an ask answer has exactly the keys action, content and reason")
    func anAnswerHasTheThreeKeys() async throws {
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .accept(content: [askAnswerField: .boolean(true)])) { _ in
                let output = try await runAskSnippet(
                    """
                    const answer = await \(askCall(ConfirmAsk.self, "{ message: \(askMessageLiteral) }"));
                    return { keys: Object.keys(answer).sort(), action: answer.action };
                    """,
                    under: stub.context)

                let probe = try RunOutput.decoded(AskKeysProbe.self, from: output)
                #expect(probe.keys == ["action", "content", "reason"])
            }
        }
    }

    /// An accept that is not a valid answer to the form is a decline with the
    /// invalid-answer reason.
    @Test("an accept that is not a valid answer gives a decline with the invalid-answer reason")
    func anInvalidAcceptIsADecline() async throws {
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(
                run: stub, answering: .accept(content: [askAnswerField: .string("not a boolean")])
            ) { _ in
                let answer = try await askAnswer(
                    of: askCall(ConfirmAsk.self, "{ message: \(askMessageLiteral) }"), under: stub.context)

                #expect(answer.action == "decline")
                #expect(answer.content == "null")
                #expect(answer.reason?.hasPrefix(ElicitationRequestedSchema.invalidAnswerReasonPrefix) == true)
            }
        }
    }

    // MARK: - The request

    /// Each question of the tool says that the model asked it.
    @Test("each ask question carries the source model")
    func eachQuestionCarriesTheSourceModel() async throws {
        for call in askCalls {
            // No folder: the ask tool has no root folder.
            try await withStubRun(workingDirectory: nil) { stub in
                try await withScriptedElicitationSink(run: stub, answering: .decline) { sink in
                    _ = try await askAnswer(of: call, under: stub.context)
                    let request = try #require(await sink.observedRequest)

                    #expect(request.typedSource == .model, "the call was: \(call)")
                    #expect(request.source == askQuestionSourceText, "the call was: \(call)")
                }
            }
        }
    }

    /// `sensitive: true` of `form ask` goes to the request. With no
    /// `sensitive`, the request is not sensitive.
    @Test("form ask passes its sensitive flag; the default is false", arguments: [(", sensitive: true", true), ("", false)])
    func formAskPassesTheSensitiveFlag(field: String, expected: Bool) async throws {
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .decline) { sink in
                _ = try await askAnswer(
                    of: askCall(FormAsk.self, "{ message: \(askMessageLiteral), requestedSchema: \(askFormSchemaLiteral)\(field) }"),
                    under: stub.context)
                let request = try #require(await sink.observedRequest)

                #expect(request.sensitive == expected)
            }
        }
    }

    /// `form ask` has no `url` argument: a model has no URL flow to
    /// complete. The URL mode stays for a tool and an MCP server.
    @Test("form ask takes message, requestedSchema and sensitive, and no url")
    func formAskTakesNoURL() throws {
        let form = try #require(try AskTool().operationDescriptors.first { $0.opString == FormAsk.opString })

        #expect(form.parameters.map(\.name) == ["message", "requestedSchema", "sensitive"])
    }

    // MARK: - The exposure and the model names

    /// Each operation of the tool is tool only: a UI does not ask itself a
    /// question.
    @Test("each ask operation is tool only")
    func eachOperationIsToolOnly() throws {
        #expect(try AskTool().operationDescriptors.allSatisfy { $0.exposure == .tool })
    }

    /// The tool gives no operation to the GraphQL field view.
    @Test("the ask tool has no operation in the GraphQL field view")
    func theToolHasNoGraphQLField() throws {
        #expect(try AskTool().fieldOperationDescriptors.isEmpty)
    }

    /// The model name of each operation, which the description tells the
    /// model to send as `op`, finds the descriptor of that operation.
    @Test("the model op of each ask operation finds its descriptor", arguments: askOpStrings)
    func theModelOpFindsTheDescriptor(opString: String) throws {
        let operation = try #require(askOperationTypes.first { $0.opString == opString })
        let arguments = try GeneratedContent(json: #"{ "op": "\#(askModelName(operation).op)" }"#)

        #expect(try AskTool().operationDescriptor(for: arguments)?.opString == opString)
    }

    /// The model reads the answer of a direct call as the JSON text of the
    /// answer object.
    @Test("a direct call of the ask tool gives the JSON text of the answer")
    func aDirectCallGivesTheJSONTextOfTheAnswer() async throws {
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .accept(content: [askAnswerField: .boolean(true)])) { _ in
                let op = askModelName(ConfirmAsk.self).op
                let arguments = try GeneratedContent(json: #"{ "op": "\#(op)", "message": "Proceed?" }"#)
                let text = try await ToolContext.$current.withValue(stub.context) {
                    try await AskTool().call(arguments: arguments)
                }

                #expect(
                    try JSONDecoder().decode(AskDirectAnswer.self, from: Data(text.utf8))
                        == AskDirectAnswer(action: "accept", content: true, reason: nil))
            }
        }
    }

    // MARK: - Argument errors

    /// A call whose arguments are not a question that the form can hold
    /// gives a corrective text with the reason, and sends no request. The
    /// order is fixed: the bad call answers, then the snippet asks one valid
    /// question, and the sink answers it. Thus the valid question is the only
    /// request that the sink observed.
    @Test("an ask call with bad arguments gives a corrective with the reason, and sends no request", arguments: askArgumentErrors)
    func aBadCallGivesACorrectiveAndSendsNoRequest(argumentError: AskArgumentError) async throws {
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .decline) { sink in
                let output = try await runAskSnippet(
                    """
                    const corrective = await \(argumentError.call);
                    await \(askCall(ConfirmAsk.self, "{ message: \(askFollowUpMessageLiteral) }"));
                    return corrective;
                    """,
                    under: stub.context)

                let corrective = try RunOutput.decoded(String.self, from: output)
                #expect(corrective.contains(argumentError.reasonFragment), "the corrective was: \(corrective)")
                #expect(await sink.deliveries(count: 1) == [.delivered])
                #expect(await sink.requests.map(\.message) == [askFollowUpMessage])
            }
        }
    }

    // MARK: - The mount and the user presence

    /// `withAsk(_:)` mounts one verb for each operation under `tools.ask`.
    @Test("withAsk mounts one tools.ask verb for each ask operation")
    func withAskMountsEachOperation() throws {
        let registry = try makeAskRegistry()

        #expect(registry.surface.entries.map(\.path).sorted() == askOperationTypes.map(askPath).sorted())
    }

    /// A headless run has no user to ask. A `tools.ask` call there gets the
    /// no-user hint.
    @Test("a tools.ask call in a headless run gets the no-user hint")
    func aHeadlessCallGetsTheNoUserHint() async throws {
        let output = try await runAskSnippet(
            "return await \(askCall(ConfirmAsk.self, "{ message: \(askMessageLiteral) }"));",
            under: makeAskContext(userPresence: .headless),
            registry: try MultiTool.Builder(mode: .open).buildRegistry())

        #expect(output.contains(askNoUserPresentHintText), "the output was: \(output)")
    }

    /// In an interactive run, a registry with no `ask` tool gives the usual
    /// unknown-tool hint, and not the no-user hint.
    @Test("a tools.ask call in an interactive run with no ask tool gets no no-user hint")
    func anInteractiveCallWithNoAskToolGetsNoNoUserHint() async throws {
        let output = try await runAskSnippet(
            "return await \(askCall(ConfirmAsk.self, "{ message: \(askMessageLiteral) }"));",
            under: makeAskContext(userPresence: .interactive),
            registry: try MultiTool.Builder(mode: .open).buildRegistry())

        #expect(!output.contains(askNoUserPresentHintText), "the output was: \(output)")
    }

    // MARK: - A headless session

    /// Multitool does not mount the `ask` tool by itself: the host mounts it
    /// only when a person is present. A builder that never calls `withAsk`
    /// gives the model no `ask` verb.
    @Test("a builder with no withAsk gives the model no ask verb")
    func aBuilderWithNoAskGivesNoAskVerb() throws {
        let surface = try MultiTool.Builder(mode: .open)
            .addTool(WeatherTool())
            .addTool(CitiesTool())
            .addGroup(named: "github", [GithubCreateIssueTool(), GithubSearchTool()])
            .build()

        #expect(
            !surface.entries.contains { $0.path.split(separator: ".").first == Substring(AskTool.toolName) },
            "the paths were: \(surface.entries.map(\.path))")
    }

    /// A question of the `ask` tool in a headless session gets a cancel with
    /// the no-user reason at once.
    @Test("a headless ask call gives a cancel with the no-user reason")
    func aHeadlessAskCallGivesACancelWithTheNoUserReason() async throws {
        let (answer, _) = try await Self.headlessDirectAskCall()

        #expect(answer == AskDirectAnswer(action: "cancel", content: nil, reason: RunPlane.noUserPresentReason))
    }

    /// A question of the `ask` tool in a headless session posts no
    /// elicitation event.
    @Test("a headless ask call posts no elicitation event")
    func aHeadlessAskCallPostsNoElicitationEvent() async throws {
        let (_, sink) = try await Self.headlessDirectAskCall()

        #expect(await sink.questions.isEmpty)
    }

    /// A question of the `ask` tool in a headless session opens no Needs
    /// Input item on the run plane.
    @Test("a headless ask call opens no Needs Input item")
    func aHeadlessAskCallOpensNoNeedsInputItem() async throws {
        let (_, sink) = try await Self.headlessDirectAskCall()

        #expect(await sink.itemsAtQuestions.isEmpty)
    }

    // MARK: - Search

    /// The searchTools index finds an `ask` verb first for each search word,
    /// in a catalog that has other tools too.
    @Test("a search finds an ask verb first for each search word", arguments: ["ask", "question", "confirm", "choose", "elicit"])
    func aSearchFindsAnAskVerb(word: String) async throws {
        let surface = try MultiTool.Builder(mode: .open)
            .addTool(WeatherTool())
            .addTool(CitiesTool())
            .addGroup(named: "github", [GithubCreateIssueTool(), GithubSearchTool()])
            .withAsk(AskTool())
            .build()
        let searcher = MetadataSearcher(items: surface.entries, mode: .retrieval)

        let first = try await searcher.entries(forPlainText: word, limit: 1).first?.path

        #expect(first?.hasPrefix("\(AskTool.toolName).") == true, "the first path was: \(String(describing: first))")
    }

    // MARK: - The removed elicit globals

    /// The sandbox has no `elicit` global, in an interactive and in a
    /// headless run.
    @Test("the sandbox has no elicit global", arguments: [UserPresence.interactive, .headless])
    func theSandboxHasNoElicitGlobal(presence: UserPresence) async throws {
        let output = try await runAskSnippet("return typeof elicit;", under: makeAskContext(userPresence: presence))

        #expect(try RunOutput.decoded(String.self, from: output) == "undefined")
    }

    // MARK: - The scripted elicitation sink

    /// The watch task of a ``ScriptedElicitationSink`` is not a task of the
    /// session, thus the close of the session does not end it. The scoped
    /// form must end it before it returns, so that nothing of one test waits
    /// on after that test. The order is fixed: the scope returns, the session
    /// closes, and then the test reads the end flag of the watch one time.
    @Test("the watch of a scripted elicitation sink ends when its scope ends")
    func theWatchOfAScriptedElicitationSinkEndsWithItsScope() async throws {
        // No folder: the ask tool has no root folder.
        let sink = try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .decline) { $0 }
        }

        #expect(await sink.watchEnded, "the watch task still waits after its scope and the close")
    }

    /// The call to `respond` resumes the snippet before the watch records the
    /// delivery. This test holds the record step at a gate. The order is
    /// fixed: the snippet returns, the test reads the deliveries, the read
    /// starts to wait and opens the gate, and then the watch records. A read
    /// that returns before the record sees no delivery and a closed gate.
    @Test("a read of the elicitation deliveries waits until the sink recorded them")
    func theDeliveriesReadWaitsForTheRecord() async throws {
        let record = TestGate()
        // No folder: the ask tool has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(
                run: stub,
                answering: .accept(content: [askAnswerField: .string("sah")]),
                holdingRecordAt: record
            ) { sink in
                let answer = try await askAnswer(
                    of: askCall(TextAsk.self, "{ message: \(askMessageLiteral) }"), under: stub.context)
                #expect(answer.action == "accept")

                let deliveries = await sink.deliveries(count: 1)
                let recordWasOpen = record.isOpen
                // Let the watch go on, so that the scope can end it.
                record.open()

                #expect(recordWasOpen, "the read of the deliveries returned before the record step")
                #expect(deliveries == [.delivered])
            }
        }
    }

    // MARK: - A headless session: helpers

    /// Calls `confirm ask` as a direct tool under a context of a headless
    /// session, and gives the answer and the sink of the context.
    ///
    /// The sink accepts each question that it gets, thus a question that went
    /// out ends, and no wait of the test stays open.
    ///
    /// - Returns: the answer as the model reads it, and the sink of the context.
    /// - Throws: what `AskTool.init()` or the call throws, or a decode error.
    private static func headlessDirectAskCall() async throws -> (answer: AskDirectAnswer, sink: AnsweringEventSink) {
        let runPlane = RunPlane(userPresence: .headless)
        let sink = AnsweringEventSink(answeringOn: runPlane, with: .accept(content: [askAnswerField: .boolean(true)]))
        let arguments = try GeneratedContent(json: #"{ "op": "\#(askModelName(ConfirmAsk.self).op)", "message": "\#(askMessage)" }"#)
        let text = try await ToolContext.$current.withValue(askContext(on: runPlane, sink: sink)) {
            try await AskTool().call(arguments: arguments)
        }
        return (try JSONDecoder().decode(AskDirectAnswer.self, from: Data(text.utf8)), sink)
    }

    /// Makes a session context over `runPlane` that posts to `sink`, with no
    /// Router session.
    ///
    /// - Parameters:
    ///   - runPlane: the run plane of the context.
    ///   - sink: the sink of the context.
    /// - Returns: the context.
    fileprivate static func askContext(on runPlane: RunPlane, sink: any OperationEventSink) -> ToolContext {
        ToolContext(
            sessionID: ULID(),
            runPlane: runPlane,
            sink: sink,
            tool: "runCode",
            op: "runCode",
            completionToken: ToolContext.makeCompletionToken(),
            isCancelled: { false },
            inlineSettleGrace: FormerDefaults.inlineSettleGrace,
            correctiveRetryCap: nil,
            personNoticeSink: DroppingPersonNoticeSink(),
            // No folder: these tests read only the answers of a person, and no tool reads a folder.
            workingDirectory: nil
        )
    }
}

// MARK: - Fixtures

/// The one field of the form of each operation but `form ask`. The name is
/// written here, and not read from the source, so that the test holds the
/// field that the owner accepted.
private let askAnswerField = "answer"

/// The source of each question of the tool. The text is written here, and
/// not read from the source, so that the test holds the text of the design.
private let askQuestionSourceText = "model"

/// The hint that a headless run gets for a `tools.ask` call. The text is
/// written here, and not read from the source, so that the test holds the
/// text that the owner accepted.
private let askNoUserPresentHintText = "tools.ask is not available: no user is present in this session"

/// The question of each call of this suite.
private let askMessage = "Proceed?"

/// The JS string literal of ``askMessage``.
private let askMessageLiteral = "\"\(askMessage)\""

/// The question that a snippet asks after a bad call, so that the sink
/// observes one request.
private let askFollowUpMessage = "Go on?"

/// The JS string literal of ``askFollowUpMessage``.
private let askFollowUpMessageLiteral = "\"\(askFollowUpMessage)\""

/// The two options of each `choose ask` and `choose many ask` call.
private let askOptions = ["us", "eu"]

/// The JS array literal of ``askOptions``.
private let askOptionsLiteral = "[\"us\", \"eu\"]"

/// The JS literal of the form of each `form ask` call of this suite.
private let askFormSchemaLiteral =
    "{ type: \"object\", properties: { repo: { type: \"string\", title: \"Repository\" } }, required: [\"repo\"] }"

/// The form of ``askFormSchemaLiteral``.
private let askFormSchema = ElicitationRequestedSchema(
    properties: ["repo": .string(ElicitationStringSchema(title: "Repository"))], required: ["repo"])

/// The `min` and `max` counts of the `choose many ask` round trip.
private let askPickLimits = (minimum: 1, maximum: 2)

/// The `min` and `max` limits of the `number ask` round trip.
private let askNumberLimits = (minimum: 1, maximum: 10)

/// The answer of the `number ask` round trip: a whole number in
/// ``askNumberLimits``.
private let askWholeAnswer = 3

/// Each operation type of the tool, in tool order.
private let askOperationTypes: [any OperationDefinition.Type] = [
    TextAsk.self, NumberAsk.self, ConfirmAsk.self, ChooseAsk.self, ChooseManyAsk.self, FormAsk.self,
]

/// The op string of each operation type of the tool, in tool order. A closure
/// reads each one: a key path on an existential metatype crashes the
/// compiler (Swift 6.4.2) in a `@Test` argument.
private let askOpStrings = askOperationTypes.map { $0.opString }

/// The `<noun>.<verb>` path of one operation: the snippet name of its model
/// name.
///
/// - Parameter operation: the operation type.
/// - Returns: the path, for example `ask.confirm`.
private func askPath(_ operation: any OperationDefinition.Type) -> String {
    "\(AskTool.toolName).\(askModelName(operation).snippet)"
}

/// The model name of one operation in the tool (`ModelOperationName` of
/// Extras): the `op` of a direct call and the snippet name.
///
/// - Parameter operation: the operation type.
/// - Returns: the model name, for example `confirm`.
private func askModelName(_ operation: any OperationDefinition.Type) -> ModelOperationName {
    ModelOperationName.of(verb: operation.verb, noun: operation.noun, toolNoun: AskTool.toolName)
}

/// The JS expression of one call of an operation.
///
/// - Parameters:
///   - operation: the operation type.
///   - arguments: the JS literal of the argument object.
/// - Returns: the call, for example `tools.ask.confirm({ message: "?" })`.
private func askCall(_ operation: any OperationDefinition.Type, _ arguments: String) -> String {
    "tools.\(askPath(operation))(\(arguments))"
}

/// One call of each operation, with its required arguments only.
private let askCalls = [
    askCall(TextAsk.self, "{ message: \(askMessageLiteral) }"),
    askCall(NumberAsk.self, "{ message: \(askMessageLiteral) }"),
    askCall(ConfirmAsk.self, "{ message: \(askMessageLiteral) }"),
    askCall(ChooseAsk.self, "{ message: \(askMessageLiteral), options: \(askOptionsLiteral) }"),
    askCall(ChooseManyAsk.self, "{ message: \(askMessageLiteral), options: \(askOptionsLiteral) }"),
    askCall(FormAsk.self, "{ message: \(askMessageLiteral), requestedSchema: \(askFormSchemaLiteral) }"),
]

/// The answer of one call, as the snippet reports it.
struct AskAnswerProbe: Decodable, Equatable {
    /// The `action` of the answer.
    let action: String

    /// `JSON.stringify` of the `content` of the answer.
    let content: String

    /// The `reason` of the answer, or `nil` when it is `null`.
    let reason: String?
}

/// The keys of one answer, and its `action`, which the snippet returns so
/// that its value carries what the call returned.
private struct AskKeysProbe: Decodable {
    /// The sorted keys of the answer.
    let keys: [String]

    /// The `action` of the answer.
    let action: String
}

/// The answer of a direct call of `confirm ask`, as the model reads it.
private struct AskDirectAnswer: Decodable, Equatable {
    /// The `action` of the answer.
    let action: String

    /// The `content` of the answer, or `nil` when it is `null`.
    let content: Bool?

    /// The `reason` of the answer, or `nil` when it is `null`.
    let reason: String?
}

/// One call, the answer that the sink gives to it, the form that it must
/// send, and the content that the snippet must get.
struct AskRoundTrip: Sendable, CustomTestStringConvertible {
    /// The JS expression of the call.
    let call: String

    /// The content of the accept.
    let answer: [String: ElicitationValue]

    /// The form that the call must send.
    let schema: ElicitationRequestedSchema

    /// `JSON.stringify` of the `content` that the snippet must get.
    let content: String

    /// The call, as the name of the test case.
    var testDescription: String { call }

    /// Makes a round trip whose form has the one required field `answer`.
    ///
    /// - Parameters:
    ///   - call: the JS expression of the call.
    ///   - answer: the value of the `answer` field of the accept.
    ///   - field: the schema of the `answer` field.
    ///   - content: `JSON.stringify` of the expected `content`.
    init(call: String, answer: ElicitationValue, field: ElicitationPrimitiveSchema, content: String) {
        self.call = call
        self.answer = [askAnswerField: answer]
        self.schema = ElicitationRequestedSchema(properties: [askAnswerField: field], required: [askAnswerField])
        self.content = content
    }

    /// Makes a round trip with a form of its own.
    ///
    /// - Parameters:
    ///   - call: the JS expression of the call.
    ///   - answer: the content of the accept.
    ///   - schema: the form that the call must send.
    ///   - content: `JSON.stringify` of the expected `content`.
    init(call: String, answer: [String: ElicitationValue], schema: ElicitationRequestedSchema, content: String) {
        self.call = call
        self.answer = answer
        self.schema = schema
        self.content = content
    }
}

/// The round trip of each operation, with and without its optional
/// arguments.
let askRoundTrips: [AskRoundTrip] = [
    AskRoundTrip(
        call: askCall(TextAsk.self, "{ message: \(askMessageLiteral) }"),
        answer: .string("Ada"), field: .string(ElicitationStringSchema()), content: "\"Ada\""),
    AskRoundTrip(
        call: askCall(TextAsk.self, "{ message: \(askMessageLiteral), format: \"email\", pattern: \"[a-z]+@example[.]com\" }"),
        answer: .string("ada@example.com"),
        field: .string(ElicitationStringSchema(format: .email, pattern: "[a-z]+@example[.]com")),
        content: "\"ada@example.com\""),
    AskRoundTrip(
        call: askCall(NumberAsk.self, "{ message: \(askMessageLiteral) }"),
        answer: .number(0.5), field: .number(ElicitationNumberSchema(type: .number)), content: "0.5"),
    AskRoundTrip(
        call: askCall(
            NumberAsk.self,
            "{ message: \(askMessageLiteral), min: \(askNumberLimits.minimum), max: \(askNumberLimits.maximum), integer: true }"),
        answer: .number(Double(askWholeAnswer)),
        field: .number(
            ElicitationNumberSchema(
                type: .integer, minimum: Double(askNumberLimits.minimum), maximum: Double(askNumberLimits.maximum))),
        content: "\(askWholeAnswer)"),
    AskRoundTrip(
        call: askCall(ConfirmAsk.self, "{ message: \(askMessageLiteral) }"),
        answer: .boolean(true), field: .boolean(ElicitationBooleanSchema()), content: "true"),
    AskRoundTrip(
        call: askCall(ChooseAsk.self, "{ message: \(askMessageLiteral), options: \(askOptionsLiteral) }"),
        answer: .string("eu"), field: .singleSelect(ElicitationSingleSelectSchema(values: askOptions)),
        content: "\"eu\""),
    AskRoundTrip(
        call: askCall(ChooseManyAsk.self, "{ message: \(askMessageLiteral), options: \(askOptionsLiteral) }"),
        answer: .stringArray(["us"]), field: .multiSelect(ElicitationMultiSelectSchema(values: askOptions)),
        content: "[\"us\"]"),
    AskRoundTrip(
        call: askCall(
            ChooseManyAsk.self,
            "{ message: \(askMessageLiteral), options: \(askOptionsLiteral), min: \(askPickLimits.minimum), max: \(askPickLimits.maximum) }"),
        answer: .stringArray(["us", "eu"]),
        field: .multiSelect(
            ElicitationMultiSelectSchema(
                values: askOptions, minItems: askPickLimits.minimum, maxItems: askPickLimits.maximum)),
        content: "[\"us\",\"eu\"]"),
    AskRoundTrip(
        call: askCall(FormAsk.self, "{ message: \(askMessageLiteral), requestedSchema: \(askFormSchemaLiteral) }"),
        answer: ["repo": .string("multitool")], schema: askFormSchema, content: "{\"repo\":\"multitool\"}"),
    AskRoundTrip(
        call: askCall(FormAsk.self, "{ message: \(askMessageLiteral), requestedSchema: JSON.stringify(\(askFormSchemaLiteral)) }"),
        answer: ["repo": .string("multitool")], schema: askFormSchema, content: "{\"repo\":\"multitool\"}"),
]

/// One call with arguments that are not a question the form can hold.
struct AskArgumentError: Sendable, CustomTestStringConvertible {
    /// The JS expression of the bad call.
    let call: String

    /// A part of the reason that the corrective must hold.
    let reasonFragment: String

    /// The call, as the name of the test case.
    var testDescription: String { call }
}

/// The bad calls: options that the user cannot tell apart, limits that no
/// answer can satisfy, a format or a pattern that the form cannot hold, and
/// a form that is not valid.
let askArgumentErrors: [AskArgumentError] = [
    AskArgumentError(call: askCall(ChooseAsk.self, "{ message: \"Pick\", options: [] }"), reasonFragment: "one or more"),
    AskArgumentError(
        call: askCall(ChooseAsk.self, "{ message: \"Pick\", options: [\"us\", \"us\"] }"), reasonFragment: "different"),
    AskArgumentError(
        call: askCall(ChooseManyAsk.self, "{ message: \"Pick\", options: [\"us\"], min: 2 }"),
        reasonFragment: "min is more than the count of options"),
    AskArgumentError(
        call: askCall(ChooseManyAsk.self, "{ message: \"Pick\", options: [\"us\", \"eu\"], min: 2, max: 1 }"),
        reasonFragment: "min is more than max"),
    AskArgumentError(
        call: askCall(ChooseManyAsk.self, "{ message: \"Pick\", options: [\"us\"], max: -1 }"),
        reasonFragment: "max must be a whole number, 0 or more"),
    AskArgumentError(call: askCall(TextAsk.self, "{ message: \"Name?\", format: \"phone\" }"), reasonFragment: "phone"),
    AskArgumentError(
        call: askCall(TextAsk.self, "{ message: \"Name?\", pattern: \"(\" }"), reasonFragment: "not a valid regular expression"),
    AskArgumentError(
        call: askCall(NumberAsk.self, "{ message: \"How many?\", min: 5, max: 1 }"), reasonFragment: "min is more than max"),
    AskArgumentError(
        call: askCall(NumberAsk.self, "{ message: \"How many?\", min: 0.2, max: 0.8, integer: true }"),
        reasonFragment: "no whole number"),
    AskArgumentError(
        call: askCall(FormAsk.self, "{ message: \"Pick\", requestedSchema: \"not json\" }"),
        reasonFragment: "requestedSchema"),
    AskArgumentError(
        call: askCall(FormAsk.self, "{ message: \"Pick\", requestedSchema: { type: \"object\", properties: { a: { type: \"object\" } } } }"),
        reasonFragment: "requestedSchema"),
]

/// Makes the registry with the `ask` tool and no other tool.
///
/// - Returns: the registry.
/// - Throws: what `AskTool.init()` or `buildRegistry()` throws.
private func makeAskRegistry() throws -> MultiTool.Registry {
    try MultiTool.Builder(mode: .open).withAsk(AskTool()).buildRegistry()
}

/// Runs one snippet through a `runCode` tool over `registry`, under
/// `context`.
///
/// - Parameters:
///   - code: the snippet to run.
///   - context: the ambient session context of the call.
///   - registry: the registry of the run, or `nil` for the registry with the
///     `ask` tool.
/// - Returns: the rendered `runCode` result.
/// - Throws: what the registry build or `MultiTool.call(arguments:)` throws.
private func runAskSnippet(
    _ code: String, under context: ToolContext, registry: MultiTool.Registry? = nil
) async throws -> String {
    let multiTool = MultiTool(registry: try registry ?? makeAskRegistry())
    return try await ToolContext.$current.withValue(context) {
        try await multiTool.call(arguments: RunCodeArguments(code: code))
    }
}

/// Runs one call under `context`, and gives what the snippet got.
///
/// - Parameters:
///   - call: the JS expression of the call.
///   - context: the ambient session context of the call.
/// - Returns: the answer, with `content` as `JSON.stringify` of it.
/// - Throws: when the run fails, or when its output does not decode.
private func askAnswer(of call: String, under context: ToolContext) async throws -> AskAnswerProbe {
    let output = try await runAskSnippet(
        """
        const answer = await \(call);
        return { action: answer.action, content: JSON.stringify(answer.content), reason: answer.reason };
        """,
        under: context)
    return try RunOutput.decoded(AskAnswerProbe.self, from: output)
}

/// Makes a session context whose run plane has the user presence
/// `userPresence`, with no Router session.
///
/// - Parameter userPresence: tells if a user can answer questions.
/// - Returns: the context.
private func makeAskContext(userPresence: UserPresence) -> ToolContext {
    AskToolTests.askContext(on: RunPlane(userPresence: userPresence), sink: RecordingEventSink())
}
