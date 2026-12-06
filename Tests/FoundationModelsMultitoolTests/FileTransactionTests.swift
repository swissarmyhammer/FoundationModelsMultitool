import Foundation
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

        /// The permissions of the file.
        var permissions: Int? {
            get throws {
                try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
            }
        }
    }

    @Test(arguments: Volume.allCases)
    func theUndoPutsAReplacedFileBack(volume: Volume) throws {
        let fixture = try Fixture()
        var transaction = volume.transaction
        try transaction.commit(AtomicWriter.stage(Data("new".utf8), to: fixture.file), existingFile: .replaced)
        #expect(try String(contentsOf: fixture.file, encoding: .utf8) == "new")

        try transaction.undoLast()

        #expect(try fixture.texts == ["file.txt": "old"])
        #expect(try fixture.permissions == Self.permissions)
    }

    @Test(arguments: Volume.allCases)
    func theUndoPutsARemovedFileBack(volume: Volume) throws {
        let fixture = try Fixture()
        var transaction = volume.transaction
        try transaction.remove(fixture.file)
        #expect(!FileManager.default.fileExists(atPath: fixture.file.path))

        try transaction.undoLast()

        #expect(try fixture.texts == ["file.txt": "old"])
        #expect(try fixture.permissions == Self.permissions)
    }

    @Test(arguments: Volume.allCases)
    func theUndoRemovesANewFile(volume: Volume) throws {
        let fixture = try Fixture()
        let new = fixture.root.appendingPathComponent("new.txt")
        var transaction = volume.transaction
        try transaction.commit(AtomicWriter.stage(Data("new".utf8), to: new), existingFile: .refused)

        try transaction.undoLast()

        #expect(try fixture.texts == ["file.txt": "old"])
    }

    @Test(arguments: Volume.allCases)
    func theUndoOfARemoveKeepsTheFileOfAnotherWriter(volume: Volume) throws {
        let fixture = try Fixture()
        var transaction = volume.transaction
        try transaction.remove(fixture.file)
        try Data("other writer".utf8).write(to: fixture.file)

        #expect(throws: AtomicWriter.DestinationExistsError.self) { try transaction.undoLast() }

        #expect(try String(contentsOf: fixture.file, encoding: .utf8) == "other writer")
        let kept = try #require(transaction.keptFiles.first)
        #expect(try String(contentsOf: kept.keptAt, encoding: .utf8) == "old")
    }

    @Test(arguments: Volume.allCases)
    func theUndoOfAReplaceKeepsTheFileOfAnotherWriter(volume: Volume) throws {
        let fixture = try Fixture()
        var transaction = volume.transaction
        try transaction.commit(AtomicWriter.stage(Data("new".utf8), to: fixture.file), existingFile: .replaced)
        #expect(fixture.file.replaceByAnotherWriter())

        #expect(throws: AtomicWriter.DestinationExistsError.self) { try transaction.undoLast() }

        #expect(try Data(contentsOf: fixture.file) == URL.otherWriterData)
        let kept = try #require(transaction.keptFiles.first)
        #expect(try String(contentsOf: kept.keptAt, encoding: .utf8) == "old")
    }

    @Test(arguments: Volume.allCases)
    func theUndoOfANewFileKeepsTheFileOfAnotherWriter(volume: Volume) throws {
        let fixture = try Fixture()
        let new = fixture.root.appendingPathComponent("new.txt")
        var transaction = volume.transaction
        try transaction.commit(AtomicWriter.stage(Data("new".utf8), to: new), existingFile: .refused)
        #expect(new.replaceByAnotherWriter())

        try transaction.undoLast()

        #expect(try Data(contentsOf: new) == URL.otherWriterData)
    }

    @Test(arguments: Volume.allCases)
    func aRemoveRefusesAFolder(volume: Volume) throws {
        let fixture = try Fixture()
        var transaction = volume.transaction

        #expect(throws: AtomicWriteError.self) { try transaction.remove(fixture.root) }

        #expect(try fixture.texts == ["file.txt": "old"])
    }

    @Test(arguments: Volume.allCases)
    func theEndDeletesTheFilesThatTheStepsReplacedOrRemoved(volume: Volume) throws {
        let fixture = try Fixture()
        let other = fixture.root.appendingPathComponent("other.txt")
        try Data("other".utf8).write(to: other)
        var transaction = volume.transaction
        try transaction.commit(AtomicWriter.stage(Data("new".utf8), to: fixture.file), existingFile: .replaced)
        try transaction.remove(other)

        transaction.finish()

        #expect(try fixture.texts == ["file.txt": "new"])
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
        transaction.finish()

        #expect(try fixture.texts == ["file.txt": "old"])
    }
}
