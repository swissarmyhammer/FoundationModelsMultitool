// `SessionsPayloadReaderTests` — how the `sessions` tool reads a key with no
// value next to a key with a value (TestudoApp D250, D86).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``SessionsPayloadReader`` through the calls of the tool. The tests
/// of `show sessions` and of the old folder name of `add session` are in the
/// suites of those operations. The table of the spellings of each parameter is
/// in `ParameterSpellingTableTests`.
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
        "a key with no value does not hide an alias with a value in a call with no op",
        arguments: SessionsEditTests.blankValues)
    func aBlankKeyHidesNoAliasWithNoOp(_ blank: String) async throws {
        let changed = try await Self.call(
            """
            {"id": \(blank), "sessionId": "\(Self.targetID.ulidString)", "title": \(blank), "name": "\(Self.newTitle)"}
            """)

        #expect(changed.title == Self.newTitle, "answer: \(changed.answer)")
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

    @Test("a list with a null filter and another spelling of it reads the spelling with a value")
    func aNullHidesNoOtherSpelling() async throws {
        let directory = InMemorySessionDirectory()
        let trashed = Fixtures.summary()
        directory.register(trashed)
        _ = try await directory.trash(trashed.id, by: .user(clientID: "test"))
        let tool = try SessionsTool(directory: directory)

        let answer = try await tool.call(
            arguments: GeneratedContent(
                json: #"{"op": "list sessions", "filter": null, "Filter": "is:trashed"}"#))

        #expect(answer.contains(trashed.id.ulidString), "answer: \(answer)")
    }

    @Test("an empty list is a value: with another list of the tags, it gives the conflict")
    func anEmptyListIsAValue() async throws {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: Self.targetID, tags: []))

        let json = #"{"op": "tag session", "id": "\#(Self.targetID.ulidString)", "tags": [], "Tags": ["new"]}"#
        let answer = try await Fixtures.asCaller(in: directory) { _ in
            try await SessionsTool(directory: directory).call(arguments: GeneratedContent(json: json))
        }

        #expect(answer.contains("The call gives the parameter tags two times, as Tags and tags"), "answer: \(answer)")
        #expect(try await Fixtures.summary(of: Self.targetID, in: directory).tags == [])
    }

    @Test("two different titles give the conflict, and change nothing")
    func twoTitlesChangeNothing() async throws {
        let json = #"{"op": "edit session", "id": "\#(Self.targetID.ulidString)", "title": "a", "name": "b"}"#

        let called = try await Self.call(json)

        #expect(called.answer.contains("The call gives the parameter title two times"), "answer: \(called.answer)")
        #expect(called.title == "build fix")
    }

    @Test("a blank key of a call with no op is read as its other spelling with a value, not lost")
    func aBlankKeyIsReadAsItsOtherSpelling() async throws {
        let blank = try await Self.call(#"{"folder": "", "cwd": "/b"}"#)
        let given = try await Self.call(#"{"folder": "/b"}"#)

        #expect(blank.answer == given.answer)
    }

    /// The payload of a list of the sessions with a tag that no session has.
    private static let filteredList = ##"{"op": "all sessions", "filter": "#review"}"##

    @Test(
        "the reader reads a payload in one wrapper as it reads the payload",
        arguments: [
            filteredList, ##"{"arguments": {"op": "sessions_list", "filter": "#review"}}"##,
            ##"{"arguments": "{\"op\": \"listSessions\", \"filter\": \"#review\"}"}"##,
            ##"{"Arguments": {"OP": "list sessions", "filter": "#review"}}"##,
        ])
    func aPayloadInOneWrapperIsThePayload(_ json: String) async throws {
        let plain = try await Self.call(##"{"op": "list sessions", "filter": "#review"}"##)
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
