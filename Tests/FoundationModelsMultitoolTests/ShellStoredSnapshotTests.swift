import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The tests of `ShellOutputChunkStream.storedSnapshot(for:)`: a snapshot, `nil`
/// for a token with no output, or an error for an output that does not read.
@Suite("The stored snapshot of a host", .ownsTemporaryDirectories)
struct ShellStoredSnapshotTests {

    /// Runs `echo hi` with a live view of the host.
    ///
    /// - Returns: The live view, and the record of the command.
    private static func run() async throws -> (live: ShellOutputChunkStream, record: CommandRecord) {
        let directory = TestSupport.makeTemporaryDirectory(named: "ShellStoredSnapshotTests")
        let state = try ShellState(preferredDirectory: directory.appendingPathComponent(".shell"))
        let live = ShellOutputChunkStream()
        var runner = ShellRunner(state: state, registry: ProcessRegistry())
        runner.outputChunkStream = live
        _ = try await Execute(runner: runner).call(arguments: ExecuteArguments(command: "echo hi"))
        return (live, try #require(await state.listCommands().first))
    }

    @Test("an output that reads gives its snapshot")
    func anOutputThatReadsGivesItsSnapshot() async throws {
        let (live, record) = try await Self.run()

        let snapshot = try #require(try live.storedSnapshot(for: record.id))

        #expect(snapshot == live.snapshot(for: record.id))
        #expect(String(decoding: snapshot.stdout.bytes, as: UTF8.self) == "hi\n")
    }

    @Test("a token with no output gives nil")
    func aTokenWithNoOutputGivesNil() async throws {
        let (live, _) = try await Self.run()

        #expect(try live.storedSnapshot(for: "nope") == nil)
    }

    @Test("an output that does not read throws, and the old form gives nil")
    func anOutputThatDoesNotReadThrows() async throws {
        let (live, record) = try await Self.run()
        try FileManager.default.removeItem(at: record.output.folder)

        #expect(throws: ShellStateError.self) { _ = try live.storedSnapshot(for: record.id) }
        #expect(live.snapshot(for: record.id) == nil)
    }
}
