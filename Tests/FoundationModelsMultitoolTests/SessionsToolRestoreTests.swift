// `SessionsToolRestoreTests` — `restore session`, the restore of a session
// from the Trash of the `sessions` tool (D204 (c)).
//
// The `id` of a restore takes `<id>`, `@<id>`, `<short id>`,
// `@<short id>` and `@<slug>` through the one reader of the tool. For this
// operation only, a short id and a slug match only the sessions in the Trash:
// first in the folder of the caller, then in all the sessions. The other
// operations keep the rule that a session in the Trash matches only its id. Each
// case uses its own `InMemorySessionDirectory`, and reads the state of the
// directory after the call, so it proves the change and not only the text of
// the answer. No case waits.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for `restore session` of the `sessions` tool.
@Suite("SessionsToolRestoreTests", .ownsTemporaryDirectories)
struct SessionsToolRestoreTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of the operation under test.
    private static let restoreOp = "restore session"

    /// The op string of `edit session`, which never reads the Trash.
    private static let editOp = "edit session"

    /// A folder that is not the folder of the caller.
    private static let otherFolder = URL(fileURLWithPath: "/work/other")

    /// A second folder that is not the folder of the caller.
    private static let thirdFolder = URL(fileURLWithPath: "/work/third")

    /// The title of each session of the slug cases.
    private static let buildTitle = "Build fix"

    /// The slug of ``buildTitle``.
    private static let buildSlug = "build-fix"

    /// The new title of the rename case.
    private static let newTitle = "Parser review"

    /// The words of the corrective of an ambiguous reference.
    private static let ambiguousWords = "names more than one session"

    /// The words of the corrective of a session that is not in the Trash.
    private static let notInTrashWords = "is not in the Trash"

    /// The call of the code-mode verb `list` that the corrective about a
    /// session id names. `listSessions` is no name of the verb.
    private static let listSessionsVerb = "Call list (op `list sessions`)"

    // MARK: - Helpers

    /// Calls each payload in order as the caller of one stub run.
    ///
    /// - Parameters:
    ///   - payloads: The payloads, in order.
    ///   - directory: The directory of the tool.
    /// - Returns: The answer of each call, in order.
    /// - Throws: What the tool throws.
    private static func answers(
        to payloads: [GeneratedContent], in directory: InMemorySessionDirectory
    ) async throws -> [String] {
        let tool = try SessionsTool(directory: directory)
        return try await Fixtures.asCaller(in: directory) { _ in
            try await payloads.mappedInOrder { payload in try await tool.call(arguments: payload) }
        }
    }

    /// Calls one operation as the caller of a stub run.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - fields: The fields of the operation.
    ///   - directory: The directory of the tool.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func answer(
        _ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)], in directory: InMemorySessionDirectory
    ) async throws -> String {
        try #require(try await answers(to: [Fixtures.payload(op, fields)], in: directory).first)
    }

    /// Moves each session in `sessions` to the Trash with the directory, as
    /// the user.
    ///
    /// - Parameters:
    ///   - sessions: The sessions.
    ///   - directory: The directory.
    /// - Throws: What the directory throws.
    private static func trash(_ sessions: [SessionSummary], in directory: InMemorySessionDirectory) async throws {
        for session in sessions {
            _ = try await directory.trash(session.id, by: .user(clientID: "test"))
        }
    }

    // MARK: - The forms of a reference

    /// The form of a reference to one session, written from its summary.
    struct ReferenceForm: Sendable, CustomTestStringConvertible {
        /// The name of the form in the test report.
        let name: String

        /// The `id` text of the form for a session.
        let text: @Sendable (SessionSummary) -> String

        /// The name of the case in the test report.
        var testDescription: String { name }
    }

    /// Each form of a reference that the card names.
    static let referenceForms: [ReferenceForm] = [
        ReferenceForm(name: "@<slug>") { _ in "@\(buildSlug)" },
        ReferenceForm(name: "<short id>") { $0.shortID },
        ReferenceForm(name: "@<short id>") { "@\($0.shortID)" },
        ReferenceForm(name: "<id>") { $0.id.ulidString },
        ReferenceForm(name: "@<id>") { "@\($0.id.ulidString)" },
    ]

    @Test("trash, then restore session by each form of a reference, makes the session idle", arguments: referenceForms)
    func restoreSessionByEachFormMakesTheSessionIdle(_ form: ReferenceForm) async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(title: Self.buildTitle, folder: Self.otherFolder)
        directory.register(target)

        _ = try await Self.answers(
            to: [
                Fixtures.payload("trash session", [("id", target.id.ulidString)]),
                Fixtures.payload(Self.restoreOp, [("id", form.text(target))]),
            ],
            in: directory)

        #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle)
    }

    @Test("restore session gives the session, its agent and its folder")
    func restoreSessionGivesTheIdentity() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)
        try await Self.trash([target], in: directory)

        let output = try await Self.answer(Self.restoreOp, [("id", target.id.ulidString)], in: directory)

        #expect(output.contains(target.id.ulidString), "output was: \(output)")
        #expect(output.contains(Fixtures.agentID), "output was: \(output)")
        #expect(output.contains(Self.otherFolder.path), "output was: \(output)")
    }

    @Test("restore session with @<slug> takes the session in the Trash in the folder of the caller first")
    func restoreSessionWithASlugPrefersTheFolderOfTheCaller() async throws {
        let directory = InMemorySessionDirectory()
        let elsewhere = Fixtures.summary(title: Self.buildTitle, folder: Self.otherFolder)
        let local = Fixtures.summary(title: Self.buildTitle)
        directory.register(elsewhere)
        directory.register(local)
        try await Self.trash([elsewhere, local], in: directory)

        _ = try await Self.answer(Self.restoreOp, [("id", "@\(Self.buildSlug)")], in: directory)

        #expect(try await Fixtures.summary(of: local.id, in: directory).state == .idle)
        #expect(try await Fixtures.summary(of: elsewhere.id, in: directory).state == .trashed)
    }

    @Test("restore session with @<slug> passes over a session with that slug that is not in the Trash")
    func restoreSessionWithASlugPassesOverALiveSession() async throws {
        let directory = InMemorySessionDirectory()
        let live = Fixtures.summary(title: Self.buildTitle)
        let trashed = Fixtures.summary(title: Self.buildTitle, folder: Self.otherFolder)
        directory.register(live)
        directory.register(trashed)
        try await Self.trash([trashed], in: directory)

        _ = try await Self.answer(Self.restoreOp, [("id", "@\(Self.buildSlug)")], in: directory)

        #expect(try await Fixtures.summary(of: trashed.id, in: directory).state == .idle)
    }

    // MARK: - Refusals

    @Test("restore session with a slug of two sessions in the Trash gives AMBIGUOUS_REFERENCE with each match")
    func restoreSessionWithAnAmbiguousSlugListsEachMatch() async throws {
        let directory = InMemorySessionDirectory()
        let first = Fixtures.summary(title: Self.buildTitle, folder: Self.otherFolder)
        let second = Fixtures.summary(title: Self.buildTitle, folder: Self.thirdFolder)
        directory.register(first)
        directory.register(second)
        try await Self.trash([first, second], in: directory)

        let output = try await Self.answer(Self.restoreOp, [("id", "@\(Self.buildSlug)")], in: directory)

        #expect(output.contains(Self.ambiguousWords), "output was: \(output)")
        #expect(output.contains(Self.buildTitle), "output was: \(output)")
        for match in [first, second] {
            #expect(output.contains(match.id.ulidString), "output was: \(output)")
            #expect(output.contains(match.workingDirectory.path), "output was: \(output)")
            #expect(try await Fixtures.summary(of: match.id, in: directory).state == .trashed)
        }
    }

    @Test("restore session of a session that is not in the Trash gives the NOT_IN_TRASH corrective")
    func restoreSessionOfASessionThatIsNotInTheTrashIsACorrective() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)

        let output = try await Self.answer(Self.restoreOp, [("id", target.id.ulidString)], in: directory)

        #expect(output.contains(Self.notInTrashWords), "output was: \(output)")
        #expect(output.contains(target.id.ulidString), "output was: \(output)")
    }

    @Test("restore session with a slug of no session in the Trash gives the corrective that names listSessions")
    func restoreSessionWithASlugOfNoTrashedSessionNamesListSessions() async throws {
        let directory = InMemorySessionDirectory()
        let live = Fixtures.summary(title: Self.buildTitle, folder: Self.otherFolder)
        directory.register(live)

        let output = try await Self.answer(Self.restoreOp, [("id", "@\(Self.buildSlug)")], in: directory)

        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
        #expect(output.contains(Self.buildSlug), "output was: \(output)")
    }

    @Test("edit session with a title and the slug of a session in the Trash still finds no session")
    func editSessionTitleWithTheSlugOfATrashedSessionFindsNoSession() async throws {
        let directory = InMemorySessionDirectory()
        let trashed = Fixtures.summary(title: Self.buildTitle, folder: Self.otherFolder)
        directory.register(trashed)
        try await Self.trash([trashed], in: directory)

        let output = try await Self.answer(
            Self.editOp, [("id", "@\(Self.buildSlug)"), ("title", Self.newTitle)], in: directory)

        #expect(output.contains(Self.listSessionsVerb), "output was: \(output)")
        #expect(try await Fixtures.summary(of: trashed.id, in: directory).title == Self.buildTitle)
    }

    // MARK: - The other names, and the endpoint

    @Test("the aliases of restore from the shared Trash table restore the session", arguments: [
        "untrash session", "untrash", "putBack session", "putBack",
    ])
    func eachAliasRestoresTheSession(_ op: String) async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)
        try await Self.trash([target], in: directory)

        let output = try await Self.answer(op, [("id", target.id.ulidString)], in: directory)

        #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle, "output was: \(output)")
    }

    @Test("unarchive session is no name of an operation: the session stays in the Trash")
    func unarchiveIsNoName() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)
        try await Self.trash([target], in: directory)

        let output = try await Self.answer("unarchive session", [("id", target.id.ulidString)], in: directory)

        #expect(!output.contains(Self.editOp), "output was: \(output)")
        #expect(try await Fixtures.summary(of: target.id, in: directory).state == .trashed)
    }

    @Test(
        "untrashSession and putBackSession are refused with a correction that names restoreSession",
        arguments: ["untrashSession", "putBackSession"])
    func theOldNamesOfTheMutationAreRefused(_ field: String) async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)
        try await Self.trash([target], in: directory)

        let reply = try await Fixtures.asCaller(in: directory) { _ in
            try await GraphQLReply.run(
                "mutation { \(field)(input: {id: \"\(target.id.ulidString)\"}) { id } }",
                on: SessionsGraph.endpoint(of: directory))
        }

        #expect(reply.refusesWrongName(correctingTo: "restoreSession"), "errors: \(reply.messages)")
    }

    @Test("restoreSession restores the session")
    func theMutationRestoresTheSession() async throws {
        let field = "restoreSession"
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)
        try await Self.trash([target], in: directory)

        let reply = try await Fixtures.asCaller(in: directory) { _ in
            try await GraphQLReply.run(
                "mutation { \(field)(input: {id: \"\(target.id.ulidString)\"}) { id state trashedAt } }",
                on: SessionsGraph.endpoint(of: directory))
        }
        let session = try reply.object(field)

        #expect(session["state"] as? String == "IDLE")
        #expect(session["trashedAt"] is NSNull)
        #expect(try await Fixtures.summary(of: target.id, in: directory).state == .idle)
    }

    @Test("restoreSession of a session that is not in the Trash gives NOT_IN_TRASH with the text of the tool")
    func theMutationOfASessionOutsideTheTrashIsRefused() async throws {
        let directory = InMemorySessionDirectory()
        let target = Fixtures.summary(folder: Self.otherFolder)
        directory.register(target)

        let byTool = try await Self.answer(Self.restoreOp, [("id", target.id.ulidString)], in: directory)
        let byGraph = try await Fixtures.asCaller(in: directory) { _ in
            try await GraphQLReply.run(
                "mutation { restoreSession(input: {id: \"\(target.id.ulidString)\"}) { id } }",
                on: SessionsGraph.endpoint(of: directory))
        }

        #expect(byGraph.codes == ["NOT_IN_TRASH"])
        #expect(byGraph.messages == [byTool])
    }
}
