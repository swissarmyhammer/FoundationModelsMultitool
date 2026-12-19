// `ToolInvokerOperationTests` — the `op` of a tool that describes its
// operations, and the answer of a model's call that does not validate.
//
// The enum of `op` in the schema of such a tool lists only the model forms
// that a constrained model is shown. The resolver of the tool decides what an
// `op` is (the declared `verb noun` name, a verb synonym, a verb family) and
// answers an unknown op in band, thus `ToolInvoker` does not check `op`
// against the enum. A model's call that does not validate gets the coded
// refusal as the answer of the tool; a snippet's call still throws, thus the
// snippet can catch the error.

import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool

/// Tests of the `op` check and of the model door of ``ToolInvoker``.
@Suite(.ownsTemporaryDirectories) struct ToolInvokerOperationTests {
    /// The name of the temporary directory of one test.
    private static let testDirectoryName = "ToolInvokerOperationTests"

    /// The file that each `files` call reads.
    private static let fileName = "a.txt"

    /// The content of ``fileName``.
    private static let fileContent = "hello from the file"

    /// A path that no file has.
    private static let missingFileName = "missing.txt"

    /// The two-part refusal that a model's call gets as its answer.
    private struct Refusal: Decodable {
        /// The code of the refusal.
        let code: String

        /// The text for a person.
        let message: String

        /// The text for the model: what to send next.
        let correction: String
    }

    /// The `files` tool over a new session root that holds ``fileName``.
    ///
    /// - Returns: The tool.
    /// - Throws: When the file does not write, or the tool does not build.
    private static func makeFilesTool() throws -> FilesTool {
        let root = TestSupport.makeTemporaryDirectory(named: testDirectoryName)
        try Data(fileContent.utf8).write(to: root.appendingPathComponent(fileName, isDirectory: false))
        return try FilesTool(root: root)
    }

    /// Calls the `files` tool through ``ToolInvoker/invoke(_:content:)`` with
    /// one `op` and one `path`.
    ///
    /// - Parameters:
    ///   - op: The op of the call.
    ///   - path: The path of the call.
    /// - Returns: The answer of the tool.
    /// - Throws: What the invoker throws.
    private static func invokeFiles(op: String, path: String = fileName) async throws -> String {
        try await ToolInvoker.invoke(
            makeFilesTool(), content: SessionsToolFixtures.payload(op, [("path", path)]))
    }

    /// The fields of the answer of `trash file` that the synonym test reads.
    private struct TrashAnswer: Decodable {
        /// Whether the call moved the item to the Trash.
        let trashed: Bool

        /// Why nothing went to the Trash.
        let correction: String?
    }

    /// The `enum` of the `op` property in the encoded schema of the `files`
    /// tool: the model forms that a constrained model is shown.
    private struct OpEnumSchema: Decodable {
        /// One property.
        struct Property: Decodable {
            /// The allowed values, or `nil` for a property with no enum.
            let `enum`: [String]?
        }

        /// The properties of the schema, by name.
        let properties: [String: Property]
    }

    /// Decodes the two-part refusal of a model door answer.
    ///
    /// - Parameter answer: The answer of ``ToolInvoker/answer(_:content:)``.
    /// - Returns: The refusal.
    /// - Throws: When the answer is not a refusal.
    private static func refusal(in answer: any PromptRepresentable) throws -> Refusal {
        let text = try #require(answer as? String)
        return try JSONDecoder().decode(Refusal.self, from: Data(text.utf8))
    }

    // MARK: - The resolver decides `op`

    /// The precondition of the three resolver tests below: the `enum` of `op`
    /// holds none of their op forms, thus each of them fails while the enum
    /// check of `op` stays.
    ///
    /// A production change that fails this test: the schema of the `files`
    /// tool puts `read file`, `delete` or `fetch` into the `enum` of `op`.
    @Test("the op enum of the files tool holds only short forms, not the forms that the resolver reads")
    func opEnumOfTheFilesToolHoldsNoResolverForm() throws {
        let schema = try JSONDecoder().decode(
            OpEnumSchema.self, from: JSONEncoder().encode(try Self.makeFilesTool().parameters))

        let allowed = Set(try #require(schema.properties["op"]?.enum))

        #expect(allowed.isDisjoint(with: ["read file", "delete", "fetch"]))
    }

    /// A production change that fails this test: `ToolInvoker` checks the
    /// `op` of a tool that describes its operations against the enum, which
    /// lists only the short model forms.
    @Test("a declared verb noun op reaches the resolver and runs")
    func declaredOpNameReachesTheResolver() async throws {
        let answer = try await Self.invokeFiles(op: "read file")

        #expect(answer.contains(Self.fileContent))
    }

    /// A production change that fails this test: `ToolInvoker` refuses the
    /// verb synonym `delete` before the resolver reads it as `trash file`.
    @Test("a verb synonym op reaches the resolver and runs the operation it names")
    func verbSynonymOpReachesTheResolver() async throws {
        let answer = try await Self.invokeFiles(op: "delete", path: Self.missingFileName)

        let trash = try JSONDecoder().decode(TrashAnswer.self, from: Data(answer.utf8))
        #expect(!trash.trashed && trash.correction != nil)
    }

    /// A production change that fails this test: `ToolInvoker` refuses the
    /// family word `fetch` before the resolver reads it as `read file`.
    @Test("a verb family word op reaches the resolver and runs")
    func familyWordOpReachesTheResolver() async throws {
        let answer = try await Self.invokeFiles(op: "fetch")

        #expect(answer.contains(Self.fileContent))
    }

    /// A production change that fails this test: `ToolInvoker` refuses an
    /// unknown op with its own enum message, before the resolver gives its
    /// corrective.
    @Test("an op that the resolver does not know gets the corrective of the resolver")
    func unknownOpGetsTheCorrectiveOfTheResolver() async throws {
        let payload = SessionsToolFixtures.payload("frobnicate", [("path", Self.fileName)])
        // A new tool for each call: the resolver counts its correctives, thus
        // the first corrective of each tool is the same text.
        let corrective = try await Self.makeFilesTool().call(arguments: payload)

        let answer = try await ToolInvoker.invoke(try Self.makeFilesTool(), content: payload)

        #expect(answer == corrective)
    }

    /// A production change that fails this test: `ToolInvoker` refuses a call
    /// with no `op` as a missing required argument, before the resolver infers
    /// the op from the keys or gives its corrective (card ^5m91f20).
    @Test("a call with no op reaches the resolver and gets the answer of a direct call")
    func missingOpReachesTheResolver() async throws {
        let payload = try ArgumentMarshaler.marshalArguments(.object(["path": .string(Self.fileName)]))
        // A new tool for each call: the resolver counts its correctives.
        let direct = try await Self.makeFilesTool().call(arguments: payload)

        let answer = try await ToolInvoker.invoke(try Self.makeFilesTool(), content: payload)

        #expect(answer == direct)
    }

    /// A production change that fails this test: `ToolInvoker` skips the
    /// enum check of each property named `op`, also of a tool that does not
    /// describe its operations.
    @Test("the op of a tool that does not describe operations stays checked by its enum")
    func opOfAPlainToolStaysCheckedByItsEnum() async throws {
        let content = try ArgumentMarshaler.marshalArguments(.object(["op": .string("run")]))

        await #expect {
            try await ToolInvoker.invoke(OpChoiceTool(), content: content)
        } throws: { error in
            (error as? ToolInvokerError).map { $0.kind == .guideViolation && $0.field == "op" } ?? false
        }
    }

    /// A production change that fails this test: `ToolInvoker` skips each
    /// check of `op` of a tool that describes its operations, not only its
    /// enum check.
    @Test("the op of a tool that describes operations stays checked by its type")
    func opOfAnOperationToolStaysCheckedByItsType() async throws {
        let content = GeneratedContent(
            properties: [("op", 42), ("path", Self.fileName)] as [(String, any ConvertibleToGeneratedContent)],
            uniquingKeysWith: { _, new in new })

        await #expect {
            try await ToolInvoker.invoke(try Self.makeFilesTool(), content: content)
        } throws: { error in
            (error as? ToolInvokerError).map { $0.kind == .typeMismatch && $0.field == "op" } ?? false
        }
    }

    /// A production change that fails this test: the normalization before
    /// layer 1 changes the letter case of the `op` of a tool that describes
    /// its operations to a value of the enum, and notes it, though the
    /// resolver decides what an `op` is.
    @Test("the op of a tool that describes operations is not changed to a value of its enum")
    func opOfAnOperationToolIsNotChangedToAnEnumValue() async throws {
        let content = SessionsToolFixtures.payload("READ", [("path", Self.fileName)])

        let (_, notes) = try await ToolInvoker.invokeNoting(try Self.makeFilesTool(), content: content, binding: nil)

        #expect(notes.isEmpty)
    }

    // MARK: - A model's call gets the refusal as its answer

    /// A production change that fails this test: the model door throws the
    /// validation failure, which does not go back to the model.
    @Test("a wrong type of another property on a model's call answers with the coded refusal")
    func wrongTypeOnAModelCallAnswersWithTheCodedRefusal() async throws {
        let content = SessionsToolFixtures.payload("read file", [("path", 42)])

        let answer = try await ToolInvoker.answer(try Self.makeFilesTool(), content: content)

        let refusal = try Self.refusal(in: answer)
        #expect(refusal.code == ToolInvokerRefusal.typeMismatchCode)
        #expect(refusal.message == ToolInvokerRefusal.personMessage)
        #expect(refusal.correction == "Tool \"files\" argument \"path\" must be string, got a number instead.")
    }

    /// A production change that fails this test: the model door gives one
    /// code for each kind of validation failure.
    @Test("a missing required argument on a model's call answers with its own code")
    func missingArgumentOnAModelCallAnswersWithItsCode() async throws {
        let content = try ArgumentMarshaler.marshalArguments(.object([:]))

        let answer = try await ToolInvoker.answer(RecordingTool(), content: content)

        #expect(try Self.refusal(in: answer).code == ToolInvokerRefusal.missingRequiredCode)
    }

    /// A production change that fails this test: the model door throws the
    /// failure of the decoder of `T.Arguments`, or gives it another code.
    @Test("arguments that the decoder of the tool refuses on a model's call answer with the invalid arguments code")
    func decoderRefusalOnAModelCallAnswersWithTheInvalidArgumentsCode() async throws {
        let content = try ArgumentMarshaler.marshalArguments(.object(["ratings": .array([.string("not-a-number")])]))

        let answer = try await ToolInvoker.answer(CountedTool(), content: content)

        #expect(try Self.refusal(in: answer).code == ToolInvokerRefusal.invalidArgumentsCode)
    }

    /// A production change that fails this test: the model door throws the
    /// conflict of two names of one parameter, or gives it another code.
    @Test("two names of one parameter with different values on a model's call answer with the conflict code")
    func conflictOnAModelCallAnswersWithItsCode() async throws {
        let content = try ArgumentMarshaler.marshalArguments(
            .object(["path": .string("a.txt"), "file": .string("b.txt")]))

        let answer = try await ToolInvoker.answer(TwoFolderTool(), content: content)

        #expect(try Self.refusal(in: answer).code == ToolInvokerRefusal.conflictingParameterCode)
    }

    /// A production change that fails this test: the model door throws the
    /// enum refusal of a tool that does not describe its operations.
    @Test("an op outside the enum of a plain tool on a model's call answers with the guide refusal")
    func opOutsideTheEnumOnAModelCallAnswersWithTheGuideRefusal() async throws {
        let content = try ArgumentMarshaler.marshalArguments(.object(["op": .string("run")]))

        let answer = try await ToolInvoker.answer(OpChoiceTool(), content: content)

        #expect(try Self.refusal(in: answer).code == ToolInvokerRefusal.guideViolationCode)
    }

    /// A production change that fails this test: the model door gives a
    /// refusal for a call that validates, in place of the output of the tool.
    @Test("a model's call that validates answers with the output of the tool")
    func validModelCallAnswersWithTheOutputOfTheTool() async throws {
        let content = SessionsToolFixtures.payload("read file", [("path", Self.fileName)])

        let answer = try await ToolInvoker.answer(try Self.makeFilesTool(), content: content)

        #expect(try #require(answer as? String).contains(Self.fileContent))
    }

    /// A production change that fails this test: the model door turns the
    /// error of the tool itself into a refusal.
    @Test("an error that the tool itself throws on a model's call stays a throw")
    func errorOfTheToolOnAModelCallStaysAThrow() async throws {
        let content = try ArgumentMarshaler.marshalArguments(.object(["city": .string("ATX")]))

        await #expect(throws: ThrowingToolError(message: "boom: ATX")) {
            try await ToolInvoker.answer(ThrowingTool(), content: content)
        }
    }

    /// A production change that fails this test: the model door catches each
    /// `ToolInvokerError`, also one that the tool's own call throws after the
    /// validation passed.
    @Test("a ToolInvokerError that the tool's own call throws on a model's call stays a throw")
    func invokerErrorOfTheToolOnAModelCallStaysAThrow() async throws {
        let content = try ArgumentMarshaler.marshalArguments(.object(["city": .string("ATX")]))

        await #expect(throws: NestedInvokerErrorTool.thrown) {
            try await ToolInvoker.answer(NestedInvokerErrorTool(), content: content)
        }
    }

    // MARK: - A snippet's call still throws

    /// A production change that fails this test: the snippet path answers a
    /// validation failure as a value, thus the snippet cannot catch it.
    @Test("a wrong type on a snippet's call throws an error that the snippet catches")
    func wrongTypeOnASnippetCallThrowsACatchableError() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()

        let output = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: """
                    try {
                      await tools.getTemperature({ city: 42 });
                      return "unreachable";
                    } catch (e) {
                      return e.message;
                    }
                    """))

        let message = try JSONDecoder().decode(String.self, from: Data(output.utf8))
        #expect(message.hasSuffix("Tool \"getTemperature\" argument \"city\" must be string, got a number instead."))
    }
}
