// `SnapshotsToolTests` — the behavioral suite of the `snapshots` operation
// tool: its one operation that a model sees, `take snapshot`, and its
// GraphQL-only operation `rollback snapshot`.
//
// Each test makes its own temporary git repository and its own
// `SnapshotStore` in a temporary folder outside the repository. The test opens
// the session key on the store, as `SnapshotHook` does on `SessionStart`, and
// then calls the tool under `HookSession.$current.withValue`, as Router does
// for each model call. No test reads a clock or waits for time to pass.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for ``SnapshotsTool``.
@Suite("SnapshotsToolTests", .ownsTemporaryDirectories)
struct SnapshotsToolTests {

    // MARK: - Fixtures

    /// The name of each temporary folder of a test. Thus a leaked folder is
    /// traceable to this suite.
    private static let testDirectoryName = "SnapshotsToolTests"

    /// The session key that each test opens.
    private static let sessionKey = "lineage-one"

    /// The op string of the one operation of the tool that a model sees.
    private static let takeOp = "take snapshot"

    /// The op string of the GraphQL-only operation that rolls the work tree
    /// back.
    private static let rollbackOp = "rollback snapshot"

    /// The label that a test gives to `take snapshot`.
    private static let label = "before refactor"

    /// The file that a test adds to the work tree before a snapshot.
    private static let changedFile = "changed.txt"

    /// One open session key over one temporary repository, and the tool over
    /// its store.
    private struct Fixture {

        /// The repository whose work tree the store records.
        let repository: TemporaryGitRepository

        /// The session that a test binds for each call.
        let session: HookSession

        /// The tool under test.
        let tool: SnapshotsTool

        /// Makes a repository with one commit, a store, a session key open on
        /// the store, and the tool over the store.
        ///
        /// - Throws: What the repository, the store or the tool throws.
        init() async throws {
            repository = try TemporaryGitRepository()
            try repository.write("base\n", to: "base.txt")
            try repository.commit(message: "base")
            let store = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName))
            session = HookSession(
                sessionID: "session-\(sessionKey)", sessionKey: sessionKey, parentSessionID: nil,
                workingDirectory: repository.workDirectory,
                dataDirectory: TestSupport.makeTemporaryDirectory(named: testDirectoryName))
            try await store.open(
                sessionKey: sessionKey, owner: session.sessionID, workingDirectory: repository.workDirectory)
            tool = try SnapshotsTool(store: store)
        }

        /// Calls `take snapshot` with `fields`, with the session of the
        /// fixture bound, and decodes its answer.
        ///
        /// - Parameter fields: The fields of the call, other than its `op`.
        /// - Returns: The decoded answer.
        /// - Throws: What the tool throws, or the error of the decoder.
        func take(_ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> CheckpointAnswer {
            let answer = try await HookSession.$current.withValue(session) {
                try await tool.call(arguments: SessionsToolFixtures.payload(takeOp, fields))
            }
            return try JSONDecoder().decode(CheckpointAnswer.self, from: Data(answer.utf8))
        }
    }

    /// The answer of `take snapshot` and of `rollback snapshot`, as the
    /// caller reads it: the two operations give one shape.
    private struct CheckpointAnswer: Decodable {

        /// The new checkpoint, or `nil` when no checkpoint was made.
        let checkpoint: Checkpoint?

        /// Whether no file changed after the last snapshot.
        let isUnchanged: Bool

        /// Why no snapshot was taken, or `nil`.
        let correction: String?
    }

    /// The fields of a checkpoint that the tests read.
    private struct Checkpoint: Decodable {

        /// The position of the checkpoint.
        let index: Int

        /// The event that took the snapshot, as text.
        let trigger: String

        /// The files that the checkpoint changed.
        let files: [String]
    }

    /// Makes the tool over a store with no open session key, for a test
    /// that reads only the surface of the tool.
    ///
    /// - Returns: The tool.
    /// - Throws: What the tool throws.
    private static func makeTool() throws -> SnapshotsTool {
        try SnapshotsTool(store: SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: testDirectoryName)))
    }

    // MARK: - The surface

    @Test("the tool has the name of the snapshots noun")
    func toolNameIsTheNoun() throws {
        let tool = try Self.makeTool()
        #expect(tool.name == "snapshots")
    }

    @Test("the only operation that a model sees is take snapshot")
    func onlyModelOperationIsTake() throws {
        let tool = try Self.makeTool()
        #expect(tool.modelOperationDescriptors.map(\.opString) == [Self.takeOp])
    }

    @Test("rollback snapshot is an operation of GraphQL only")
    func rollbackIsGraphQLOnly() throws {
        let tool = try Self.makeTool()
        let rollback = tool.operationDescriptors.first { $0.opString == Self.rollbackOp }
        #expect(rollback?.exposure == .graphQL)
    }

    @Test("rollback snapshot is a read, a change and a delete for the deny rules")
    func rollbackIsAReadAChangeAndADelete() throws {
        let tool = try Self.makeTool()
        let rollback = tool.operationDescriptors.first { $0.opString == Self.rollbackOp }
        #expect(rollback?.facts == [.read, .change, .delete])
    }

    @Test("take snapshot is a read and a change for the deny rules")
    func takeIsAReadAndAChange() throws {
        let tool = try Self.makeTool()
        #expect(tool.operationDescriptors.first?.facts == [.read, .change])
    }

    // MARK: - take snapshot

    @Test("take snapshot records the changed file as a new checkpoint")
    func takeRecordsTheChange() async throws {
        let fixture = try await Fixture()
        try fixture.repository.write("new\n", to: Self.changedFile)
        let answer = try await fixture.take()
        #expect(answer.checkpoint?.files == [Self.changedFile])
    }

    @Test("take snapshot gives the label in the trigger of the checkpoint")
    func takeKeepsTheLabel() async throws {
        let fixture = try await Fixture()
        try fixture.repository.write("new\n", to: Self.changedFile)
        let answer = try await fixture.take([("label", Self.label)])
        #expect(answer.checkpoint?.trigger == "label \(Self.label)")
    }

    @Test("take snapshot with no change gives isUnchanged and no checkpoint")
    func takeWithNoChangeIsUnchanged() async throws {
        let fixture = try await Fixture()
        let answer = try await fixture.take()
        #expect(answer.isUnchanged && answer.checkpoint == nil)
    }

    @Test("take snapshot with no bound session gives the correction of an unavailable store")
    func takeWithNoSessionIsCorrected() async throws {
        let fixture = try await Fixture()
        let answer = try await fixture.tool.call(arguments: SessionsToolFixtures.payload(Self.takeOp))
        let decoded = try JSONDecoder().decode(CheckpointAnswer.self, from: Data(answer.utf8))
        #expect(decoded.correction == SnapshotError.unavailable.correctiveMessage)
    }

    @Test("perform dispatches take snapshot as call does")
    func performTakes() async throws {
        let fixture = try await Fixture()
        try fixture.repository.write("new\n", to: Self.changedFile)
        let answer = try await HookSession.$current.withValue(fixture.session) {
            try await fixture.tool.perform(SessionsToolFixtures.payload(Self.takeOp))
        }
        let decoded = try JSONDecoder().decode(CheckpointAnswer.self, from: Data(answer.utf8))
        #expect(decoded.checkpoint?.index == 1)
    }

    @Test("a model call of rollback resolves no operation, because rollback is GraphQL only")
    func aModelCallOfRollbackResolvesNoOperation() throws {
        let tool = try Self.makeTool()
        #expect(tool.operationDescriptor(for: SessionsToolFixtures.payload(Self.rollbackOp)) == nil)
    }

    @Test("perform of rollback snapshot rolls the work tree back, as the rollback verb does")
    func performRollsBack() async throws {
        let fixture = try await Fixture()
        try fixture.repository.write("new\n", to: Self.changedFile)
        _ = try await fixture.take()
        let answer = try await HookSession.$current.withValue(fixture.session) {
            try await fixture.tool.perform(SessionsToolFixtures.payload(Self.rollbackOp, [("index", 0)]))
        }
        let decoded = try JSONDecoder().decode(CheckpointAnswer.self, from: Data(answer.utf8))
        let changed = fixture.repository.workDirectory.appendingPathComponent(Self.changedFile)
        #expect(decoded.checkpoint?.files == [Self.changedFile] && !decoded.isUnchanged && decoded.correction == nil)
        #expect(!FileManager.default.fileExists(atPath: changed.path))
    }
}
