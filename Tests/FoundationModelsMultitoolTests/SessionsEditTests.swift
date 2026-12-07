// `SessionsEditTests` — `edit session` of the `sessions` tool and
// `updateSession` of the `sessions` endpoint (TestudoApp D250): one call
// changes each given field, and each old operation gives the same result as the
// equal edit.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for ``EditSession`` and the `updateSession` mutation. The access rules
/// of an external client are in ``SessionsGraphMutationTests``.
@Suite("SessionsEditTests", .ownsTemporaryDirectories)
struct SessionsEditTests {
    private typealias Fixtures = SessionsToolFixtures

    /// The fields of a call.
    typealias Fields = [(String, any ConvertibleToGeneratedContent)]

    // MARK: - Fixtures

    /// The op string of `edit session`.
    private static let editOp = "edit session"

    /// The title of each session before a call.
    private static let oldTitle = "old title"

    /// The title that a call gives.
    private static let newTitle = "new title"

    /// The tags of each session before a call.
    private static let oldTags: Set<String> = ["kept", "old"]

    /// The session of each case.
    private static let targetID = ULID()

    /// The position of the session id in the text of a mutation.
    private static let idPlaceholder = "$id"

    /// Makes a directory with the session ``targetID`` in it, runs `body` as
    /// the caller session, and gives the facts of the session after it.
    ///
    /// - Parameters:
    ///   - archived: True for a session that is archived before the call.
    ///   - pinned: True for a session that is pinned before the call.
    ///   - tags: The tags of the session before the call.
    ///   - body: The call.
    /// - Returns: What `body` gave, and the session after it.
    /// - Throws: What the directory or `body` throws.
    private static func session<Answer>(
        archived: Bool = false, pinned: Bool = false, tags: Set<String> = oldTags,
        after body: (InMemorySessionDirectory) async throws -> Answer
    ) async throws -> (answer: Answer, session: SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(
            Fixtures.summary(
                id: targetID, tags: tags, title: oldTitle, pinnedAt: pinned ? Fixtures.fixedDate : nil))
        if archived {
            _ = try await directory.archive(targetID, by: .user(clientID: "test"))
        }
        let answer = try await Fixtures.asCaller(in: directory) { _ in try await body(directory) }
        return (answer, try await Fixtures.summary(of: targetID, in: directory))
    }

    /// Calls one operation of the tool on the session ``targetID``.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - fields: The fields of the call but the `id`.
    ///   - directory: The directory.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func call(_ op: String, _ fields: Fields, on directory: InMemorySessionDirectory) async throws
        -> String
    {
        try await SessionsTool(directory: directory).call(
            arguments: Fixtures.payload(op, [("id", targetID.ulidString)] + fields))
    }

    /// Runs one mutation on the session ``targetID``, as the agent.
    ///
    /// - Parameters:
    ///   - field: The mutation with its input. ``idPlaceholder`` is the id.
    ///   - directory: The directory.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws.
    private static func mutate(_ field: String, on directory: InMemorySessionDirectory) async throws -> GraphQLReply {
        let call = field.replacingOccurrences(of: idPlaceholder, with: "\"\(targetID.ulidString)\"")
        return try await GraphQLReply.run(
            "mutation { session: \(call) { id title tags state } }", on: SessionsGraph.endpoint(of: directory))
    }

    // MARK: - The equal calls

    /// One old operation, and the edit that is equal to it.
    struct EqualCase: Sendable, CustomTestStringConvertible {
        /// The op string of the old operation.
        let op: String

        /// The fields of the old operation.
        var fields: @Sendable () -> Fields = { [] }

        /// The fields of the edit.
        let edit: @Sendable () -> Fields

        /// The mutation of the old operation.
        let mutation: String

        /// The input fields of `updateSession`, with no `id`.
        let editInput: String

        /// True when the session is archived before the call.
        var archived = false

        /// True when the session is pinned before the call.
        var pinned = false

        /// The name of the case in the test report.
        var testDescription: String { op }
    }

    /// One case for each old operation that does a part of `edit session`.
    static let equalCases = [
        EqualCase(
            op: "rename session", fields: { [("title", newTitle)] }, edit: { [("title", newTitle)] },
            mutation: "renameSession(input: {id: $id, title: \"\(newTitle)\"})", editInput: "title: \"\(newTitle)\""),
        EqualCase(
            op: "tag session", fields: { [("tags", ["new"])] }, edit: { [("tags", ["kept", "new", "old"])] },
            mutation: "tagSession(input: {id: $id, tags: [\"new\"]})", editInput: "tags: [\"kept\", \"new\", \"old\"]"),
        EqualCase(
            op: "untag session", fields: { [("tags", ["old"])] }, edit: { [("tags", ["kept"])] },
            mutation: "untagSession(input: {id: $id, tags: [\"old\"]})", editInput: "tags: [\"kept\"]"),
        EqualCase(
            op: "pin session", edit: { [("pinned", true)] }, mutation: "pinSession(input: {id: $id})",
            editInput: "pinned: true"),
        EqualCase(
            op: "unpin session", edit: { [("pinned", false)] }, mutation: "unpinSession(input: {id: $id})",
            editInput: "pinned: false", pinned: true),
        EqualCase(
            op: "archive session", edit: { [("archived", true)] }, mutation: "archiveSession(input: {id: $id})",
            editInput: "archived: true"),
        EqualCase(
            op: "unarchive session", edit: { [("archived", false)] }, mutation: "unarchiveSession(input: {id: $id})",
            editInput: "archived: false", archived: true),
    ]

    @Test("an old operation and the equal edit give the same session and the same answer", arguments: equalCases)
    func anOldOperationIsAnEdit(_ equal: EqualCase) async throws {
        let start = try await Self.session(archived: equal.archived, pinned: equal.pinned) { _ in }
        let old = try await Self.session(archived: equal.archived, pinned: equal.pinned) { directory in
            try await Self.call(equal.op, equal.fields(), on: directory)
        }
        let edit = try await Self.session(archived: equal.archived, pinned: equal.pinned) { directory in
            try await Self.call(Self.editOp, equal.edit(), on: directory)
        }

        #expect(old.session != start.session)
        #expect(edit.session == old.session)
        #expect(edit.answer == old.answer)
    }

    @Test("an old mutation and the equal updateSession give the same session", arguments: equalCases)
    func anOldMutationIsAnUpdate(_ equal: EqualCase) async throws {
        let byTool = try await Self.session(archived: equal.archived, pinned: equal.pinned) { directory in
            try await Self.call(equal.op, equal.fields(), on: directory)
        }
        let documents = [equal.mutation, "updateSession(input: {id: $id, \(equal.editInput)})"]
        for document in documents {
            let byGraph = try await Self.session(archived: equal.archived, pinned: equal.pinned) { directory in
                try await Self.mutate(document, on: directory)
            }

            #expect(byGraph.answer.codes.isEmpty, "errors: \(byGraph.answer.messages)")
            #expect(byGraph.session == byTool.session, "document: \(document)")
        }
    }

    // MARK: - More than one field

    /// Each name of `edit session`.
    static let editOps = ["edit session", "update session", "change session", "update_session", "session edit", "edit"]

    @Test("one edit changes the title, the tags, the pin and the archive state", arguments: editOps)
    func oneEditChangesEachField(_ op: String) async throws {
        let edited = try await Self.session { directory in
            try await Self.call(
                op, [("name", " \(Self.newTitle) "), ("tags", ["#new", "kept"]), ("pinned", true), ("archived", true)],
                on: directory)
        }

        #expect(edited.session.title == Self.newTitle)
        #expect(edited.session.tags == ["new", "kept"])
        #expect(edited.session.isPinned)
        #expect(edited.session.state == .archived)
        #expect(edited.answer.split(separator: "\n").count == 4, "answer: \(edited.answer)")
    }

    @Test("one updateSession changes the title, the tags, the pin and the archive state, and gives the session")
    func oneUpdateChangesEachField() async throws {
        let edited = try await Self.session { directory in
            try await Self.mutate(
                "updateSession(input: {id: $id, title: \"\(Self.newTitle)\", tags: [\"new\"], pinned: true, "
                    + "archived: true})", on: directory)
        }
        let session = try edited.answer.object("session")

        #expect(session["title"] as? String == Self.newTitle)
        #expect(session["tags"] as? [String] == ["new"])
        #expect(session["state"] as? String == "ARCHIVED")
        #expect(edited.session.isPinned)
    }

    @Test("an edit with an empty list removes each tag, and keeps each other field")
    func anEmptyListRemovesEachTag() async throws {
        let edited = try await Self.session { directory in
            try await Self.call(Self.editOp, [("tags", [String]())], on: directory)
        }

        #expect(edited.session.tags.isEmpty)
        #expect(edited.session.title == Self.oldTitle)
        #expect(!edited.session.isPinned)
    }

    @Test("an edit with no id changes the caller session")
    func anEditWithNoIDChangesTheCaller() async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let callerID = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(
                arguments: Fixtures.payload(Self.editOp, [("title", Self.newTitle), ("pinned", true)]))
            return callerID
        }
        let caller = try await Fixtures.summary(of: callerID, in: directory)

        #expect(caller.title == Self.newTitle)
        #expect(caller.isPinned)
    }

    @Test("update share and the op update keep their operation", arguments: ["update", "refresh share", "refresh"])
    func updateKeepsItsOperation(_ op: String) async throws {
        let expected = try await Self.session { try await Self.call("update share", [], on: $0) }
        let answer = try await Self.session { try await Self.call(op, [], on: $0) }

        #expect(answer.answer == expected.answer)
        #expect(answer.session == expected.session)
    }

    /// The payloads that have the search parameter `includeArchived`, with and
    /// with no op.
    static let includeArchivedPayloads = [
        #"{"op": "edit session", "id": "\#(targetID.ulidString)", "title": "\#(newTitle)", "includeArchived": true}"#,
        #"{"op": "edit session", "id": "\#(targetID.ulidString)", "includeArchived": true}"#,
        #"{"id": "\#(targetID.ulidString)", "includeArchived": true}"#,
    ]

    @Test(
        "includeArchived, the name of a search parameter, never archives a session", arguments: includeArchivedPayloads)
    func includeArchivedArchivesNothing(_ json: String) async throws {
        let called = try await Self.session { directory in
            try await SessionsTool(directory: directory).call(arguments: GeneratedContent(json: json))
        }

        #expect(called.session.state == .idle, "answer: \(called.answer)")
    }

    @Test(
        "includeArchived never archives a session in the endpoint",
        arguments: ["includeArchived: true", "title: \"new title\", includeArchived: true"])
    func includeArchivedArchivesNothingInTheEndpoint(_ input: String) async throws {
        let called = try await Self.session { directory in
            try await Self.mutate("updateSession(input: {id: $id, \(input)})", on: directory)
        }

        #expect(called.session.state == .idle, "errors: \(called.answer.messages)")
        #expect(!called.answer.codes.isEmpty)
    }

    @Test("an edit of the tags removes a stored tag outside the tag rule")
    func aStoredTagOutsideTheRuleGoesAway() async throws {
        let storedTags: Set<String> = ["my tag"]
        let byTool = try await Self.session(tags: storedTags) { directory in
            try await Self.call(Self.editOp, [("title", Self.newTitle), ("tags", ["new"])], on: directory)
        }
        let byGraph = try await Self.session(tags: storedTags) { directory in
            try await Self.mutate(
                "updateSession(input: {id: $id, title: \"\(Self.newTitle)\", tags: [\"new\"]})", on: directory)
        }

        #expect(byTool.session.tags == ["new"], "answer: \(byTool.answer)")
        #expect(byTool.session.title == Self.newTitle)
        #expect(byGraph.session.tags == ["new"], "errors: \(byGraph.answer.messages)")
        #expect(byGraph.session.title == Self.newTitle)
    }

    @Test("untag session removes a stored tag outside the rule, and ignores a tag that the session does not have")
    func anUntagHasNoTagRule() async throws {
        let storedTags: Set<String> = ["my tag", "kept"]
        let byTool = try await Self.session(tags: storedTags) { directory in
            try await Self.call("untag session", [("tags", ["my tag", "not here"])], on: directory)
        }
        let byGraph = try await Self.session(tags: storedTags) { directory in
            try await Self.mutate("untagSession(input: {id: $id, tags: [\"my tag\", \"not here\"]})", on: directory)
        }

        #expect(byTool.session.tags == ["kept"], "answer: \(byTool.answer)")
        #expect(byGraph.session.tags == ["kept"], "errors: \(byGraph.answer.messages)")
        #expect(byGraph.answer.codes.isEmpty)
    }

    /// Stored tags that the normal read of a text changes.
    static let unusualTags = ["#urgent", "#my tag", "my tag ", " urgent"]

    /// Runs a change of the tags in the tool and in the endpoint.
    ///
    /// - Parameters:
    ///   - operation: The op string and the mutation.
    ///   - tags: The tags of the call.
    ///   - stored: The tags of the session before the call.
    /// - Returns: The tags after the call of the tool, and after the mutation.
    /// - Throws: What the tool or the endpoint throws.
    private static func tags(
        after operation: (op: String, mutation: String), _ tags: [String], of stored: Set<String>
    ) async throws -> [Set<String>] {
        let byTool = try await session(tags: stored) { directory in
            try await call(operation.op, [("tags", tags)], on: directory)
        }
        let list = String(decoding: try JSONEncoder().encode(tags), as: UTF8.self)
        let byGraph = try await session(tags: stored) { directory in
            try await mutate("\(operation.mutation)(input: {id: $id, tags: \(list)})", on: directory)
        }
        return [byTool.session.tags, byGraph.session.tags]
    }

    @Test("the exact text of a stored tag removes it, keeps it and adds it again", arguments: unusualTags)
    func theExactTextIsTheStoredTag(_ tag: String) async throws {
        let edit = (op: Self.editOp, mutation: "updateSession")
        let untagged = try await Self.tags(after: ("untag session", "untagSession"), [tag], of: [tag, "kept"])
        let kept = try await Self.tags(after: edit, [tag, "new"], of: [tag, "old"])
        let added = try await Self.tags(after: ("tag session", "tagSession"), [tag, "new"], of: [tag])

        #expect(untagged == [["kept"], ["kept"]])
        #expect(kept == [[tag, "new"], [tag, "new"]])
        #expect(added == [[tag, "new"], [tag, "new"]])
    }

    @Test(
        "with urgent and #urgent stored, the exact text decides; a text that is no stored tag has the normal read",
        arguments: [
            (["urgent", "#urgent"], "urgent", ["#urgent"]), (["urgent", "#urgent"], "#urgent", ["urgent"]),
            (["urgent"], "#urgent", []), (["urgent"], " urgent ", []), (["#urgent"], "urgent", ["#urgent"]),
        ] as [(Set<String>, String, Set<String>)])
    func theExactTextDecides(_ stored: Set<String>, _ given: String, _ expected: Set<String>) async throws {
        let tags = try await Self.tags(after: ("untag session", "untagSession"), [given], of: stored)

        #expect(tags == [expected, expected])
    }

    /// The blank values of a key, as JSON.
    static let blankValues = ["null", #""""#, #"" ""#]

    @Test(
        "a key with no value does not hide an alias with a value, for a rename and for an edit",
        arguments: ["rename session", "edit session"], blankValues)
    func aBlankKeyDoesNotHideAnAlias(_ op: String, _ blank: String) async throws {
        let json = """
            {"op": "\(op)", "id": \(blank), "sessionId": "\(Self.targetID.ulidString)", "title": \(blank), \
            "name": "\(Self.newTitle)"}
            """

        let changed = try await Self.session { directory in
            try await SessionsTool(directory: directory).call(arguments: GeneratedContent(json: json))
        }

        #expect(changed.session.title == Self.newTitle, "answer: \(changed.answer)")
    }

    // MARK: - Refusals

    @Test("an edit with no field to change gives INVALID_SESSION")
    func anEditWithNoFieldGivesInvalidSession() async throws {
        let start = try await Self.session { _ in }
        let byTool = try await Self.session { try await Self.call(Self.editOp, [], on: $0) }
        let byGraph = try await Self.session { try await Self.mutate("updateSession(input: {id: $id})", on: $0) }

        #expect(byTool.answer.hasPrefix("INVALID_SESSION: "), "answer: \(byTool.answer)")
        #expect(byTool.session == start.session)
        #expect(byGraph.answer.codes == ["INVALID_SESSION"])
        #expect(byGraph.session == start.session)
    }

    @Test(
        "an edit of the archive state with no id gives INVALID_SESSION, and the caller stays",
        arguments: [true, false])
    func anArchiveWithNoIDGivesInvalidSession(_ archived: Bool) async throws {
        let directory = Fixtures.directoryWithLauncher()
        let tool = try SessionsTool(directory: directory)

        let (answer, callerID) = try await Fixtures.asCaller(in: directory) { callerID in
            let fields: Fields = [("title", Self.newTitle), ("archived", archived)]
            return (try await tool.call(arguments: Fixtures.payload(Self.editOp, fields)), callerID)
        }
        let caller = try await Fixtures.summary(of: callerID, in: directory)

        #expect(answer.hasPrefix("INVALID_SESSION: "), "answer: \(answer)")
        #expect(caller.state != .archived)
        #expect(caller.title != Self.newTitle)
    }

    /// One edit with one value that is not valid and other values that are.
    struct RefusalCase: Sendable, CustomTestStringConvertible {
        /// The code of the endpoint.
        let code: String

        /// The value that is not valid, for the name of the case.
        let fault: String

        /// The fields of the edit.
        let fields: @Sendable () -> Fields

        /// The input fields of `updateSession`, with no `id`.
        let input: String

        /// True when the session is archived before the call.
        var archived = false

        /// The name of the case in the test report.
        var testDescription: String { "\(code): \(fault)" }
    }

    /// One case for each value that the edit refuses.
    static let refusalCases = [
        RefusalCase(
            code: "INVALID_SESSION", fault: "a blank title",
            fields: { [("title", " "), ("tags", ["new"]), ("pinned", true)] },
            input: "title: \" \", tags: [\"new\"], pinned: true"),
        RefusalCase(
            code: "INVALID_SESSION", fault: "a tag outside the rule",
            fields: { [("title", newTitle), ("tags", ["not valid"]), ("pinned", true)] },
            input: "title: \"\(newTitle)\", tags: [\"not valid\"], pinned: true"),
        RefusalCase(
            code: "INVALID_SESSION", fault: "a blank tag", fields: { [("title", newTitle), ("tags", [" "])] },
            input: "title: \"\(newTitle)\", tags: [\" \"]"),
        RefusalCase(
            code: "NOT_ARCHIVED", fault: "an unarchive", fields: { [("title", newTitle), ("archived", false)] },
            input: "title: \"\(newTitle)\", archived: false"),
        RefusalCase(
            code: "ARCHIVED_SESSION", fault: "an archive", fields: { [("title", newTitle), ("archived", true)] },
            input: "title: \"\(newTitle)\", archived: true", archived: true),
    ]

    @Test("an edit with one value that is not valid changes no field", arguments: refusalCases)
    func aRefusedEditChangesNothing(_ refusal: RefusalCase) async throws {
        let start = try await Self.session(archived: refusal.archived) { _ in }
        let byTool = try await Self.session(archived: refusal.archived) { directory in
            try await Self.call(Self.editOp, refusal.fields(), on: directory)
        }
        let byGraph = try await Self.session(archived: refusal.archived) { directory in
            try await Self.mutate("updateSession(input: {id: $id, \(refusal.input)})", on: directory)
        }

        #expect(byGraph.answer.codes == [refusal.code])
        #expect(byGraph.answer.toolAnswers == [byTool.answer])
        #expect(byTool.session == start.session)
        #expect(byGraph.session == start.session)
    }

    @Test("an edit with no caller session gives the corrective of an operation with no caller")
    func anEditWithNoCallerIsRefused() async throws {
        let directory = Fixtures.directoryWithLauncher()
        directory.register(Fixtures.summary(id: Self.targetID, title: Self.oldTitle))

        let answer = try await Self.call(Self.editOp, [("title", Self.newTitle)], on: directory)

        #expect(answer == SessionsToolText.noCallerSession(Self.editOp))
        #expect(try await Fixtures.summary(of: Self.targetID, in: directory).title == Self.oldTitle)
    }

    // MARK: - A call with no op

    @Test(
        "a call with no op, an id and a title renames the session, as before edit session",
        arguments: ["title", "name"])
    func aTitleWithNoOpIsARename(_ key: String) async throws {
        let fields: Fields = [("id", Self.targetID.ulidString), (key, Self.newTitle)]
        let renamed = try await Self.session { try await Self.call("rename session", [(key, Self.newTitle)], on: $0) }
        let inferred = try await Self.session { directory in
            try await SessionsTool(directory: directory).call(
                arguments: GeneratedContent(properties: fields, uniquingKeysWith: { _, new in new }))
        }

        #expect(inferred.answer == renamed.answer)
        #expect(inferred.session == renamed.session)
    }

    @Test("a call with no op, an id and tags still runs no operation")
    func tagsWithNoOpRunNoOperation() async throws {
        let start = try await Self.session { _ in }
        let fields: Fields = [("id", Self.targetID.ulidString), ("tags", ["new"])]
        let inferred = try await Self.session { directory in
            try await SessionsTool(directory: directory).call(
                arguments: GeneratedContent(properties: fields, uniquingKeysWith: { _, new in new }))
        }

        #expect(inferred.session == start.session)
        #expect(inferred.answer.contains("tag session"), "answer: \(inferred.answer)")
    }
}
