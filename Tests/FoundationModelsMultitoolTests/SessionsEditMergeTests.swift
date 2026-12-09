// `SessionsEditMergeTests` — the one-field operations of a session are in
// `edit session` (TestudoApp D250): `rename session` is an alias, `pin session`
// and `unpin session` give a corrective that names `edit session` with the
// field, and the endpoint has only `updateSession`. The archive is the Trash:
// `trash session`, `restore session` and `empty trash`, with no old name.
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

    /// The number of operations of the tool that a model sees
    /// (`exposure.includesTool`): 27 before, less the five one-field
    /// operations, with `show share` as the fourth share operation, and with
    /// `restore session` and `empty trash` of the Trash. The GraphQL-only
    /// `read message` is not one of them.
    private static let operationCount = 25

    /// The op strings that the tool does not have now. `edit message` is not
    /// an operation of the tool: a mark as read is only the `updateMessage`
    /// mutation of the endpoint (the user, 2026-12-08).
    private static let removedOps = [
        "rename session", "pin session", "unpin session", "archive session", "unarchive session", "edit message",
        "remove session",
    ]

    /// The mutations that the endpoint does not have now. `removeSession` is
    /// an alias of `trashSession`, and no field.
    private static let removedMutations: Set<String> = [
        "renameSession", "pinSession", "unpinSession", "archiveSession", "unarchiveSession", "removeSession",
    ]

    /// The title of the rename case.
    private static let newTitle = "Parser review"

    /// Makes a directory with one session.
    ///
    /// - Parameter session: The session, or `nil` for a new one. Two
    ///   directories with the same session give two calls the same id.
    /// - Returns: The directory and the session.
    private static func directory(
        with session: SessionSummary? = nil
    ) -> (InMemorySessionDirectory, SessionSummary) {
        let directory = Fixtures.directoryWithLauncher()
        let session = session ?? Fixtures.summary(title: "build fix")
        directory.register(session)
        return (directory, session)
    }

    // MARK: - The operations

    @Test("a model sees 25 operations (operationCount), none of the five one-field operations, and no edit message")
    func theToolHasNoOneFieldOperation() throws {
        let opStrings = SessionsTool.operations.filter(\.exposure.includesTool).map(\.opString)

        #expect(opStrings.count == Self.operationCount)
        #expect(Set(opStrings).isDisjoint(with: Self.removedOps))
    }

    @Test("a call with no op whose keys fit more than one operation runs edit session")
    func theDefaultOpIsEdit() {
        #expect(SessionNames.defaultOp == Self.editOp)
    }

    @Test("rename session is an alias of edit session with a title")
    func renameIsAnAliasOfEdit() async throws {
        let (renamedDirectory, session) = Self.directory()
        let (editedDirectory, _) = Self.directory(with: session)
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

    // MARK: - The correctives of the old operations

    /// One old operation that is not an alias, and the words of its
    /// corrective.
    struct RetiredCase: Sendable, CustomTestStringConvertible {
        /// The op, as the call writes it.
        let op: String

        /// The words of the field of `edit session` that the corrective names.
        let field: String

        /// The name of the case in the test report.
        var testDescription: String { op }
    }

    /// Each old operation that is not an alias, also in the spelling of code
    /// mode.
    static let retiredCases = [
        RetiredCase(op: "pin session", field: "pinned true"),
        RetiredCase(op: "unpin session", field: "pinned false"),
        RetiredCase(op: "pinSession", field: "pinned true"),
    ]

    @Test(
        "an old operation that is not an alias gives a corrective that names edit session with the field",
        arguments: retiredCases)
    func anOldOperationGivesACorrective(_ retired: RetiredCase) async throws {
        let (directory, session) = Self.directory()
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

    @Test("the description of trash session tells the effects of a trash")
    func theTrashDescriptionTellsTheEffects() throws {
        let text = try #require(SessionsTool.operations.first { $0.opString == TrashSession.opString }).description

        #expect(text.contains("background runs"), "text: \(text)")
        #expect(text.contains("hide it from the lists"), "text: \(text)")
        #expect(text.contains("deletes nothing"), "text: \(text)")
    }

    @Test("the description of restore session tells the effects of a restore")
    func theRestoreDescriptionTellsTheEffects() throws {
        let text = try #require(SessionsTool.operations.first { $0.opString == RestoreSession.opString }).description

        #expect(text.contains("in the lists again"), "text: \(text)")
        #expect(text.contains("does not start again"), "text: \(text)")
        #expect(text.contains("messages that wait"), "text: \(text)")
    }

    @Test("edit session has no parameter archived")
    func editHasNoArchived() {
        #expect(!EditSession.parameterMetadata.map(\.name).contains("archived"))
    }

    @Test("no text of the tool names an old operation that is not an alias")
    func noTextNamesAnOldOperation() throws {
        let tool = try SessionsTool(directory: InMemorySessionDirectory())
        let texts = [tool.description] + tool.operationDescriptors.flatMap { operation in
            [operation.description] + operation.parameters.map(\.description)
        }

        for text in texts {
            for op in [
                "pin session", "unpin session", "unarchive session", "unarchiveSession", "pinSession", "archive session",
                "archiveSession",
            ] {
                #expect(!text.contains(op), "text: \(text)")
            }
        }
    }

    // MARK: - The endpoint

    @Test("the endpoint has none of the five one-field mutations and no removeSession, and has the Trash")
    func theSchemaHasNoOneFieldMutation() throws {
        let schema = SessionsGraph.endpoint(of: InMemorySessionDirectory()).schema
        let mutation = try #require(try buildSchema(source: schema).mutationType)
        let names = Set(try mutation.fields().keys)

        #expect(names.isDisjoint(with: Self.removedMutations))
        #expect(names.isSuperset(of: ["updateSession", "trashSession", "restoreSession", "emptyTrash"]))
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
