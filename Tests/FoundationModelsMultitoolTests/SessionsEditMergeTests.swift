// `SessionsEditMergeTests` — the five one-field operations of a session are
// in `edit session` (TestudoApp D250): `rename session` and `archive session`
// are aliases, `pin session`, `unpin session` and `unarchive session` give a
// corrective that names `edit session` with the field, and the endpoint has
// only `updateSession` and `removeSession`.
//
// Each case uses its own `InMemorySessionDirectory`. No case waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Tests for the merge of the one-field operations of a session into
/// `edit session` and `updateSession`.
@Suite("SessionsEditMergeTests", .ownsTemporaryDirectories)
struct SessionsEditMergeTests {
    /// The fixtures of the `sessions` tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of `edit session`.
    private static let editOp = "edit session"

    /// The number of operations of the tool: 27 before, less the five
    /// one-field operations, with `show share` as the fourth share operation.
    private static let operationCount = 23

    /// The op strings that the tool does not have now. `edit message` is not
    /// an operation of the tool: a mark as read is only the `updateMessage`
    /// mutation of the endpoint (the user, 2026-12-08).
    private static let removedOps = [
        "rename session", "pin session", "unpin session", "archive session", "unarchive session", "edit message",
    ]

    /// The mutations that the endpoint does not have now.
    private static let removedMutations: Set<String> = [
        "renameSession", "pinSession", "unpinSession", "archiveSession", "unarchiveSession",
    ]

    /// The title of the rename case.
    private static let newTitle = "Parser review"

    /// Makes a directory with one session, which is archived when `archived`
    /// is true.
    ///
    /// - Parameters:
    ///   - archived: True for an archived session.
    ///   - session: The session, or `nil` for a new one. Two directories with
    ///     the same session give two calls the same id.
    /// - Returns: The directory and the session.
    /// - Throws: What the directory throws.
    private static func directory(
        archived: Bool = false, with session: SessionSummary? = nil
    ) async throws -> (InMemorySessionDirectory, SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        let session = session ?? Fixtures.summary(title: "build fix")
        directory.register(session)
        if archived {
            _ = try await directory.trash(session.id, by: .user(clientID: "test"))
        }
        return (directory, session)
    }

    // MARK: - The operations

    @Test("the tool has 23 operations, none of the five one-field operations, and no edit message")
    func theToolHasNoOneFieldOperation() throws {
        let opStrings = SessionsTool.operations.map(\.opString)

        #expect(opStrings.count == Self.operationCount)
        #expect(Set(opStrings).isDisjoint(with: Self.removedOps))
    }

    @Test("a call with no op whose keys fit more than one operation runs edit session")
    func theDefaultOpIsEdit() {
        #expect(SessionNames.defaultOp == Self.editOp)
    }

    @Test("rename session is an alias of edit session with a title")
    func renameIsAnAliasOfEdit() async throws {
        let (renamedDirectory, session) = try await Self.directory()
        let (editedDirectory, _) = try await Self.directory(with: session)
        let fields: [(String, any ConvertibleToGeneratedContent)] = [
            ("id", session.id.ulidString), ("title", Self.newTitle),
        ]

        let renamed = try await Fixtures.asCaller(in: renamedDirectory) { _ in
            try await SessionsTool(directory: renamedDirectory).call(
                arguments: Fixtures.payload("rename session", fields))
        }
        let edited = try await Fixtures.asCaller(in: editedDirectory) { _ in
            try await SessionsTool(directory: editedDirectory).call(arguments: Fixtures.payload(Self.editOp, fields))
        }

        #expect(renamed == edited)
        #expect(try await Fixtures.summary(of: session.id, in: renamedDirectory).title == Self.newTitle)
    }

    /// The ops of the aliases of `remove session`: the old verb `archive`,
    /// and `trash`, the verb of the shared session table of Extras.
    static let removeAliases = ["archive session", "trash session"]

    @Test("archive session and trash session give the answer of remove session", arguments: removeAliases)
    func eachRemoveAliasIsRemove(_ aliasOp: String) async throws {
        let (archivedDirectory, session) = try await Self.directory()
        let (removedDirectory, _) = try await Self.directory(with: session)
        let fields: [(String, any ConvertibleToGeneratedContent)] = [("id", session.id.ulidString)]

        let archived = try await Fixtures.asCaller(in: archivedDirectory) { _ in
            try await SessionsTool(directory: archivedDirectory).call(
                arguments: Fixtures.payload(aliasOp, fields))
        }
        let removed = try await Fixtures.asCaller(in: removedDirectory) { _ in
            try await SessionsTool(directory: removedDirectory).call(
                arguments: Fixtures.payload("remove session", fields))
        }

        #expect(archived == removed)
        #expect(try await Fixtures.summary(of: session.id, in: archivedDirectory).state == .trashed)
    }

    // MARK: - The correctives of the old operations

    /// One old operation that is not an alias, and the words of its
    /// corrective.
    struct RetiredCase: Sendable, CustomTestStringConvertible {
        /// The op, as the call writes it.
        let op: String

        /// The words of the field of `edit session` that the corrective names.
        let field: String

        /// True when the session is archived before the call.
        let archived: Bool

        /// The name of the case in the test report.
        var testDescription: String { op }
    }

    /// Each old operation that is not an alias, also in the spelling of code
    /// mode.
    static let retiredCases = [
        RetiredCase(op: "pin session", field: "pinned true", archived: false),
        RetiredCase(op: "unpin session", field: "pinned false", archived: false),
        RetiredCase(op: "unarchive session", field: "archived false", archived: true),
        RetiredCase(op: "pinSession", field: "pinned true", archived: false),
        RetiredCase(op: "unarchiveSession", field: "archived false", archived: true),
    ]

    @Test(
        "an old operation that is not an alias gives a corrective that names edit session with the field",
        arguments: retiredCases)
    func anOldOperationGivesACorrective(_ retired: RetiredCase) async throws {
        let (directory, session) = try await Self.directory(archived: retired.archived)
        let before = try await Fixtures.summary(of: session.id, in: directory)
        let tool = try SessionsTool(directory: directory)
        let payload = Fixtures.payload(retired.op, [("id", session.id.ulidString)])

        let (called, performed) = try await Fixtures.asCaller(in: directory) { _ in
            (try await tool.call(arguments: payload), try await tool.perform(payload))
        }

        #expect(called == performed)
        #expect(called.contains(Self.editOp), "answer: \(called)")
        #expect(called.contains(retired.field), "answer: \(called)")
        #expect(try await Fixtures.summary(of: session.id, in: directory) == before)
    }

    // MARK: - The texts

    @Test("the description of edit session tells the effects of an archive and of an unarchive")
    func theEditDescriptionTellsTheArchive() throws {
        let edit = try #require(SessionsTool.operations.first { $0.opString == Self.editOp })
        let archived = try #require(EditSession.parameterMetadata.first { $0.name == "archived" }).description

        for text in [edit.description, archived] {
            #expect(text.contains("background runs"), "text: \(text)")
            #expect(text.contains("hides it from the lists"), "text: \(text)")
            #expect(text.contains("deletes nothing"), "text: \(text)")
            #expect(text.contains("in the lists again"), "text: \(text)")
            #expect(text.contains("does not start again"), "text: \(text)")
            #expect(text.contains("messages that wait"), "text: \(text)")
        }
    }

    @Test("no text of the tool names an old operation that is not an alias")
    func noTextNamesAnOldOperation() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let texts = [tool.description] + tool.operationDescriptors.flatMap { operation in
            [operation.description] + operation.parameters.map(\.description)
        }

        for text in texts {
            for op in ["pin session", "unpin session", "unarchive session", "unarchiveSession", "pinSession"] {
                #expect(!text.contains(op), "text: \(text)")
            }
        }
    }

    // MARK: - The endpoint

    @Test("the endpoint has none of the five one-field mutations, and keeps updateSession and removeSession")
    func theSchemaHasNoOneFieldMutation() throws {
        let schema = SessionsGraph.endpoint(of: InMemorySessionDirectory()).schema
        let mutation = try #require(try buildSchema(source: schema).mutationType)
        let names = Set(try mutation.fields().keys)

        #expect(names.isDisjoint(with: Self.removedMutations))
        #expect(names.isSuperset(of: ["updateSession", "removeSession"]))
    }

    @Test("the text of pinnedSessions names updateSession with pinned")
    func thePinnedListNamesTheUpdate() throws {
        let schema = SessionsGraph.endpoint(of: InMemorySessionDirectory()).schema
        let query = try #require(try buildSchema(source: schema).queryType)
        let text = try #require(try query.fields()["pinnedSessions"]?.description)

        #expect(text.contains("updateSession with pinned"), "text: \(text)")
        #expect(!text.contains("pinSession"), "text: \(text)")
    }
}
