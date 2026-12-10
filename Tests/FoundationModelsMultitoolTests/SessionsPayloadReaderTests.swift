// `SessionsPayloadReaderTests` — how the `sessions` tool reads a key with no
// value next to a key with a value (TestudoApp D250, D86).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``SessionsPayloadReader`` through the calls of the tool. The tests
/// of `show sessions` and of the old folder name of `add session` are in the
/// suites of those operations.
@Suite("SessionsPayloadReaderTests", .ownsTemporaryDirectories)
struct SessionsPayloadReaderTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The session that the calls name.
    private static let targetID = ULID()

    /// The title that a call gives.
    private static let newTitle = "new title"

    /// Calls the tool with a JSON payload, over a directory with the session
    /// ``targetID``.
    ///
    /// - Parameter json: The payload.
    /// - Returns: The answer, and the title of the session after the call.
    /// - Throws: What the directory or the tool throws.
    private static func call(_ json: String) async throws -> (answer: String, title: String?) {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: targetID, title: "build fix"))
        let answer = try await Fixtures.asCaller(in: directory) { _ in
            try await SessionsTool(directory: directory).call(arguments: GeneratedContent(json: json))
        }
        return (answer, try await Fixtures.summary(of: targetID, in: directory).title)
    }

    @Test(
        "a blank cwd of a list gives its corrective, also next to a folder, which the list does not read",
        arguments: ["list sessions", "all sessions", "sessions_list", "listSessions", "show sessions", "get sessions"])
    func aKeyOfAnotherOperationHidesNoBlank(_ op: String) async throws {
        let alone = try await Self.call(#"{"op": "\#(op)", "cwd": ""}"#)
        let withFolder = try await Self.call(#"{"op": "\#(op)", "cwd": "", "folder": "/b"}"#)

        #expect(alone.answer.contains("absolute path"), "answer: \(alone.answer)")
        #expect(
            withFolder.answer
                == (try Fixtures.answer(alone.answer, ignoring: "folder", of: ListSessions.opString)))
    }

    @Test(
        "a key with no value does not hide an alias with a value in a call with no op",
        arguments: SessionsEditTests.blankValues)
    func aBlankKeyHidesNoAliasWithNoOp(_ blank: String) async throws {
        let changed = try await Self.call(
            """
            {"id": \(blank), "sessionId": "\(Self.targetID.ulidString)", "title": \(blank), "name": "\(Self.newTitle)"}
            """)

        #expect(changed.title == Self.newTitle, "answer: \(changed.answer)")
    }

    // MARK: - Each parameter of each operation

    /// One parameter of one operation, with each name that a call can write.
    struct ParameterCase: Sendable, CustomTestStringConvertible {
        /// The op string of the operation.
        let opString: String

        /// The name of the parameter.
        let parameter: String

        /// The other names of the parameter.
        let aliases: [String]

        /// The name of the case in the test report.
        var testDescription: String { "\(opString): \(parameter)" }

        /// Another spelling of a name that the resolver reads as the name.
        ///
        /// - Parameter name: The name.
        /// - Returns: The name in upper case, with a separator at its end.
        static func respelled(_ name: String) -> String {
            name.uppercased() + "_"
        }
    }

    /// Each parameter of each operation of the tool, from its descriptors.
    static let parameterCases: [ParameterCase] = {
        let tool = try? SessionsTool(directory: InMemorySessionDirectory())
        return (tool?.modelOperationDescriptors ?? []).flatMap { operation in
            operation.parameters.map { parameter in
                ParameterCase(opString: operation.opString, parameter: parameter.name, aliases: parameter.aliases)
            }
        }
    }()

    @Test("the table of the parameters has each operation that has a parameter")
    func theTableHasEachOperation() {
        let expected = SessionsTool.operations.filter { $0.exposure.includesTool && !$0.parameters.isEmpty }
            .map(\.opString)

        #expect(Set(Self.parameterCases.map(\.opString)) == Set(expected))
    }

    @Test("a blank name hides no other name of the same parameter that has a value", arguments: parameterCases)
    func aBlankNameHidesNoValue(_ parameterCase: ParameterCase) throws {
        let reader = SessionsPayloadReader(
            tool: try SessionsTool(directory: InMemorySessionDirectory()).operationTool)
        let names = [parameterCase.parameter] + parameterCase.aliases
        let spellings = names + names.map(ParameterCase.respelled)
        let pairs = spellings.flatMap { blank in spellings.filter { $0 != blank }.map { (blank, $0) } }
        for (blankKey, givenKey) in pairs {
            for blank in [GeneratedContent(kind: .null), GeneratedContent(" ")] {
                let fields = [
                    "op": GeneratedContent(parameterCase.opString), blankKey: blank,
                    givenKey: GeneratedContent("given"),
                ]
                let read = OperationResolver.unwrappingArguments(
                    reader.payload(of: GeneratedContent(
                        kind: .structure(properties: fields, orderedKeys: fields.keys.sorted()))))

                let value = try? read.value(String.self, forProperty: parameterCase.parameter)
                #expect(value == "given", "blank: \(blankKey), given: \(givenKey)")
            }
        }
    }

    /// The blank values of an op, as JSON.
    static let blankOps = ["null", #""""#, #"" ""#, #""\n\t""#]

    /// The spellings of the op key.
    static let opKeys = ["op", "OP", "Op", "_op", "o-p"]

    /// The forms of a payload: the fields, and the fields in an `arguments`
    /// key as an object and as a text.
    ///
    /// - Parameter fields: The fields as a JSON object.
    /// - Returns: The payloads as JSON.
    /// - Throws: When the fields do not encode as a JSON text.
    private static func wrapperForms(of fields: String) throws -> [String] {
        let text = String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
        return [fields, #"{"arguments": \#(fields)}"#, #"{"arguments": \#(text)}"#]
    }

    /// The forms of a payload in an `arguments` key next to a blank op: the
    /// fields in that key as an object and as a text.
    ///
    /// - Parameters:
    ///   - blank: The blank value of the op, as JSON.
    ///   - key: The spelling of the op key.
    ///   - fields: The fields as a JSON object.
    /// - Returns: The payloads as JSON.
    /// - Throws: When the fields do not encode as a JSON text.
    private static func formsNextToABlankOp(_ blank: String, key: String, of fields: String) throws -> [String] {
        let text = String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
        return [fields, text].map { wrapped in #"{"\#(key)": \#(blank), "arguments": \#(wrapped)}"# }
    }

    @Test("a blank op hides no other spelling of the op", arguments: blankOps, opKeys)
    func aBlankOpHidesNoOp(_ blank: String, _ blankKey: String) async throws {
        let id = Self.targetID.ulidString
        for givenKey in Self.opKeys where givenKey != blankKey {
            let fields = """
                {"\(blankKey)": \(blank), "\(givenKey)": "edit session", "id": "\(id)", "title": "\(Self.newTitle)"}
                """
            for json in try Self.wrapperForms(of: fields) {
                let changed = try await Self.call(json)
                #expect(changed.title == Self.newTitle, "payload: \(json), answer: \(changed.answer)")
            }
        }
    }

    @Test("a call with a blank op is a call with no op", arguments: blankOps, opKeys)
    func aBlankOpIsNoOp(_ blank: String, _ key: String) async throws {
        let id = Self.targetID.ulidString
        for rest in [#""id": "\#(id)", "title": "\#(Self.newTitle)""#, #""unknown": "value""#] {
            let expected = try await Self.call("{\(rest)}")
            let forms =
                try Self.wrapperForms(of: #"{"\#(key)": \#(blank), \#(rest)}"#)
                + Self.formsNextToABlankOp(blank, key: key, of: "{\(rest)}")
            for json in forms {
                let changed = try await Self.call(json)
                #expect(changed.title == expected.title, "payload: \(json), answer: \(changed.answer)")
                #expect(changed.answer == expected.answer, "payload: \(json)")
            }
        }
    }

    @Test("a blank op next to a wrapper hides no op in the wrapper", arguments: blankOps, opKeys)
    func aBlankOpNextToAWrapperHidesNoOp(_ blank: String, _ blankKey: String) async throws {
        let fields = #"{"op": "rename session", "id": "\#(Self.targetID.ulidString)", "title": "\#(Self.newTitle)"}"#
        for json in try Self.formsNextToABlankOp(blank, key: blankKey, of: fields) {
            let changed = try await Self.call(json)

            #expect(changed.title == Self.newTitle, "payload: \(json), answer: \(changed.answer)")
        }
    }

    @Test("a blank spelling of a parameter hides no operation that fits a call with no op")
    func aBlankSpellingHidesNoFittingOperation() async throws {
        let given = try await Self.call(#"{"id": "x"}"#)
        let withBlank = try await Self.call(#"{"ID": null, "id": "x"}"#)

        #expect(withBlank.answer == given.answer)
    }

    @Test("a blank spelling of a parameter keeps the operations that fit in the corrective of a call with no op")
    func aBlankSpellingKeepsTheFittingOperations() async throws {
        let given = try await Self.call(#"{"folder": "/b"}"#)
        let withBlank = try await Self.call(#"{"FOLDER": null, "folder": "/b"}"#)
        try #require(given.answer.contains(Self.fittingOperationsLead), "answer: \(given.answer)")

        #expect(withBlank.answer == given.answer)
    }

    /// The start of the sentence of the corrective of Extras that lists the
    /// operations that fit the keys of a call with no op.
    private static let fittingOperationsLead = "Operations whose parameters fit the given keys:"

    @Test("a list with a null includeRecorded and another spelling of it gives the recorded sessions")
    func aNullHidesNoOtherSpelling() async throws {
        let directory = InMemorySessionDirectory()
        let trashed = Fixtures.summary()
        directory.register(trashed)
        _ = try await directory.trash(trashed.id, by: .user(clientID: "test"))
        let tool = try SessionsTool(directory: directory)

        let answer = try await tool.call(
            arguments: GeneratedContent(
                json: #"{"op": "list sessions", "includeRecorded": null, "include_recorded": true}"#))

        #expect(answer.contains(trashed.id.ulidString), "answer: \(answer)")
    }

    @Test("an empty list is a value: it hides another spelling of the tags")
    func anEmptyListIsAValue() async throws {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: Self.targetID, tags: []))

        let json = #"{"op": "tag session", "id": "\#(Self.targetID.ulidString)", "tags": [], "Tags": ["new"]}"#
        let answer = try await Fixtures.asCaller(in: directory) { _ in
            try await SessionsTool(directory: directory).call(arguments: GeneratedContent(json: json))
        }

        #expect(try await Fixtures.summary(of: Self.targetID, in: directory).tags == [], "answer: \(answer)")
    }

    @Test("a blank key of a call with no op is read as its other spelling with a value, not lost")
    func aBlankKeyIsReadAsItsOtherSpelling() async throws {
        let blank = try await Self.call(#"{"folder": "", "cwd": "/b"}"#)
        let given = try await Self.call(#"{"folder": "/b"}"#)

        #expect(blank.answer == given.answer)
    }

    /// The payload of a list of the sessions with a tag that no session has.
    private static let filteredList = #"{"op": "show sessions", "tag": "review"}"#

    @Test(
        "the reader reads a payload in one wrapper as it reads the payload",
        arguments: [
            filteredList, #"{"arguments": {"op": "show sessions", "tag": "review"}}"#,
            #"{"arguments": "{\"op\": \"show sessions\", \"tag\": \"review\"}"}"#,
            #"{"Arguments": {"OP": "list sessions", "tag": "review"}}"#,
        ])
    func aPayloadInOneWrapperIsThePayload(_ json: String) async throws {
        let plain = try await Self.call(#"{"op": "list sessions", "tag": "review"}"#)
        let read = try await Self.call(json)

        #expect(!plain.answer.contains(Self.targetID.ulidString), "answer: \(plain.answer)")
        #expect(read.answer == plain.answer)
    }

    @Test("a payload with no op in one wrapper runs as the payload does")
    func aWrappedPayloadWithNoOpRuns() async throws {
        let renamed = try await Self.call(
            #"{"arguments": {"id": "", "sessionId": "\#(Self.targetID.ulidString)", "title": "\#(Self.newTitle)"}}"#)

        #expect(renamed.title == Self.newTitle, "answer: \(renamed.answer)")
    }

    @Test(
        "a payload in two wrappers names no operation",
        arguments: [
            #"{"arguments": {"arguments": {"op": "show sessions", "tag": "review"}}}"#,
            #"{"arguments": {"arguments": {"op": "list sessions"}}}"#,
            #"{"arguments": {"arguments": {"id": "\#(targetID.ulidString)", "title": "\#(newTitle)"}}}"#,
        ])
    func aPayloadInTwoWrappersNamesNoOperation(_ json: String) async throws {
        let unnamed = try await Self.call(#"{"arguments": {"unknown": "value"}}"#)
        let called = try await Self.call(json)

        #expect(called.answer == unnamed.answer)
        #expect(called.title != Self.newTitle)
    }
}
