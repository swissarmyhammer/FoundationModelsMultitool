import Foundation
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool

/// Tests for ``FileTransaction``: each step can be undone, and the end of the
/// transaction leaves only the files of the steps. Each test runs with the
/// calls of the system, and with the calls of a filesystem that has only the
/// plain rename.
@Suite(.ownsTemporaryDirectories) struct FileTransactionTests {
    /// The permissions of the file that a step replaces or removes.
    private static let permissions = 0o640

    /// The file systems of the tests.
    enum Volume: CaseIterable, Sendable {
        case system, withNoRenameFlags

        /// A transaction on the file system.
        var transaction: FileTransaction {
            switch self {
            case .system: FileTransaction()
            case .withNoRenameFlags: FileTransaction(renameSteps: .withNoRenameFlags)
            }
        }
    }

    /// A folder with one file.
    private struct Fixture {
        /// The folder.
        let root = TestSupport.makeTemporaryDirectory(named: "FileTransactionTests")

        /// The file, with the text `old`.
        var file: URL { root.appendingPathComponent("file.txt") }

        /// Makes the folder and the file.
        init() throws {
            try Data("old".utf8).write(to: file)
            try FileManager.default.setAttributes(
                [.posixPermissions: FileTransactionTests.permissions], ofItemAtPath: file.path)
        }

        /// The text of each entry of the folder, by its name.
        var texts: [String: String] {
            get throws {
                let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
                return try Dictionary(
                    uniqueKeysWithValues: names.map { name in
                        (name, try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8))
                    })
            }
        }
    }

    /// The steps of a transaction, on the file of a ``Fixture`` or on a free path.
    enum Step: CaseIterable, Sendable {
        case remove, replace, make

        /// The path that the step changes.
        ///
        /// - Parameter file: the file of the fixture.
        /// - Returns: the path.
        func target(for file: URL) -> URL {
            self == .make ? file.deletingLastPathComponent().appendingPathComponent("new.txt") : file
        }

        /// Does the step.
        ///
        /// - Parameters:
        ///   - target: the path that the step changes.
        ///   - transaction: the transaction.
        func run(on target: URL, in transaction: inout FileTransaction) throws {
            switch self {
            case .remove:
                try transaction.remove(target)
            case .replace, .make:
                try transaction.commit(
                    AtomicWriter.stage(Data("new".utf8), to: target),
                    existingFile: self == .make ? .refused : .replaced)
            }
        }

        /// The text at the path after the step.
        var textAfterStep: String? { self == .remove ? nil : "new" }

        /// The texts of the files that the step keeps for the undo.
        var keptTexts: [String] { self == .make ? [] : ["old"] }
    }

    @Test(arguments: Step.allCases, Volume.allCases)
    func theUndoPutsTheFolderBack(step: Step, volume: Volume) throws {
        let fixture = try Fixture()
        let target = step.target(for: fixture.file)
        var transaction = volume.transaction
        try step.run(on: target, in: &transaction)
        #expect(TestSupport.text(at: target.path) == step.textAfterStep)

        try transaction.undoLast()

        #expect(try fixture.texts == ["file.txt": "old"])
        #expect(TestSupport.permissionBits(fixture.file.path) == Self.permissions)
    }

    /// A file that a step keeps cannot go back when another writer took the
    /// path, so the undo fails. A step that keeps no file has nothing to put
    /// back, so its undo succeeds.
    @Test(arguments: Step.allCases, Volume.allCases)
    func theUndoKeepsTheFileOfAnotherWriter(step: Step, volume: Volume) throws {
        let fixture = try Fixture()
        let target = step.target(for: fixture.file)
        var transaction = volume.transaction
        try step.run(on: target, in: &transaction)
        #expect(target.replaceByAnotherWriter())

        let result = Result { try transaction.undoLast() }

        if step.keptTexts.isEmpty {
            #expect(throws: Never.self) { try result.get() }
        } else {
            #expect(throws: AtomicWriter.DestinationExistsError.self) { try result.get() }
        }
        #expect(try Data(contentsOf: target) == URL.otherWriterData)
        #expect(transaction.keptFiles.map { TestSupport.text(at: $0.keptAt.path) } == step.keptTexts)
    }

    @Test(arguments: Volume.allCases)
    func aRemoveRefusesAFolder(volume: Volume) throws {
        let fixture = try Fixture()
        var transaction = volume.transaction

        let error = #expect(throws: AtomicWriteError.self) { try transaction.remove(fixture.root) }

        #expect(error?.description == "could not remove \(fixture.root.path): it is not a regular file")
        #expect(try fixture.texts == ["file.txt": "old"])
    }

    /// Another writer removed the file before the step.
    @Test(arguments: Volume.allCases)
    func aRemoveOfAnAbsentFileSaysThatItCouldNotRemoveIt(volume: Volume) throws {
        let absent = try Fixture().root.appendingPathComponent("absent.txt")
        var transaction = volume.transaction

        let error = #expect(throws: AtomicWriteError.self) { try transaction.remove(absent) }

        #expect(error?.description == "could not remove \(absent.path): No such file or directory")
    }

    @Test(arguments: Volume.allCases)
    func theEndDeletesTheFilesThatTheStepsReplacedOrRemoved(volume: Volume) throws {
        let fixture = try Fixture()
        let other = fixture.root.appendingPathComponent("other.txt")
        try Data("other".utf8).write(to: other)
        var transaction = volume.transaction
        try transaction.commit(AtomicWriter.stage(Data("new".utf8), to: fixture.file), existingFile: .replaced)
        try transaction.remove(other)

        #expect(transaction.finish().isEmpty)

        #expect(try fixture.texts == ["file.txt": "new"])
    }

    /// The first kept file cannot be deleted, and the second one can.
    @Test(arguments: Volume.allCases)
    func theEndGivesAndLogsAFileThatItCannotDelete(volume: Volume) async throws {
        let fixture = try Fixture()
        let other = fixture.root.appendingPathComponent("other.txt")
        try Data("other".utf8).write(to: other)
        defer { TestSupport.unlockTemporaryFileLeftovers(in: fixture.root) }
        var transaction = volume.transaction
        try transaction.remove(fixture.file)
        try transaction.remove(other)
        let kept = try #require(transaction.keptFiles.first)
        #expect(TestSupport.setImmutable(kept.keptAt.path, to: true))

        let (leftFiles, records) = try await TelemetryCapture.run(
            forbidding: [fixture.root.lastPathComponent]
        ) { context in
            let leftFiles = transaction.finish()
            return (leftFiles, LogReadback.records(.temporaryFileRemovalFailed, in: context))
        }

        #expect(leftFiles == [.original(of: fixture.file, at: kept.keptAt)])
        #expect(TestSupport.temporaryFileLeftovers(in: fixture.root) == [kept.keptAt.lastPathComponent])
        #expect(records.map(\.level) == [.error])
        #expect(records.first?.metadataText(MultitoolTelemetry.LogMetadataKey.errorCode) == "\(EPERM)")
    }

    /// A file whose name has the maximum length has no space for a longer
    /// temporary name.
    @Test(arguments: Volume.allCases)
    func aRemoveWorksForAFileWithTheLongestName(volume: Volume) throws {
        let fixture = try Fixture()
        let long = fixture.root.appendingPathComponent(String(repeating: "n", count: Int(NAME_MAX)))
        try Data("long".utf8).write(to: long)
        var transaction = volume.transaction

        try transaction.remove(long)
        #expect(transaction.finish().isEmpty)

        #expect(try fixture.texts == ["file.txt": "old"])
    }
}
