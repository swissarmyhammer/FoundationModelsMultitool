import Darwin
import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Unit tests for the ``AtomicWriter`` primitive.
///
/// This suite is a port of the sibling FileTool suite. It covers the reusable
/// capabilities of the writer: parent-directory creation for a deep target,
/// the staged multi-file commit, permission preservation, cleanup on a failed
/// stage, and the encoding and line-ending hooks the `edit file` operation
/// consumes. The operation-level behaviors arrive with the write verb of task
/// ^p238zzp and the edit verb of task ^v5xap97, which commits
/// ``EditEngine``'s content through this writer.
@Suite(.ownsTemporaryDirectories) struct AtomicWriterTests {
    // MARK: Mode and byte constants

    /// The permission bits of an executable script (`rwxr-xr-x`).
    private static let executableFileMode = 0o755

    /// The permissions of a directory that the owner cannot write.
    private static let readOnlyDirectoryMode = 0o555

    /// The permissions that make a read-only directory removable again.
    private static let writableDirectoryMode = 0o755

    /// The UTF-8 byte-order mark bytes (`EF BB BF`).
    private static let utf8ByteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// Bytes that are not valid UTF-8, thus a decode must reject them.
    private static let invalidUTF8Bytes = Data([0xFF, 0xFE, 0x00, 0x01, 0xFF, 0x80])

    // MARK: Parent-directory creation

    @Test func writeCreatesMissingParentDirectories() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target =
            root
            .appendingPathComponent("deep", isDirectory: true)
            .appendingPathComponent("nested", isDirectory: true)
            .appendingPathComponent("file.txt", isDirectory: false)

        try AtomicWriter.write(Data("content\n".utf8), to: target)

        #expect(try Data(contentsOf: target) == Data("content\n".utf8))
    }

    // MARK: Staged multi-file commit

    @Test func stageCreatesTempInDestinationDirectoryWithoutTouchingDestination() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        try Data("original\n".utf8).write(to: target)

        let staged = try AtomicWriter.stage(Data("staged\n".utf8), to: target)

        // The temp sits in the destination's own directory, not the destination.
        #expect(staged.temporaryURL.deletingLastPathComponent().path == root.path)
        #expect(FileManager.default.fileExists(atPath: staged.temporaryURL.path))
        #expect(staged.temporaryURL.path != target.path)
        // The destination is untouched until commit.
        #expect(try Data(contentsOf: target) == Data("original\n".utf8))

        staged.discard()
    }

    @Test func commitMakesDestinationEqualStagedData() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")

        let staged = try AtomicWriter.stage(Data("staged\n".utf8), to: target)
        // A fresh target has no permission bits to preserve.
        #expect(staged.permissionBits == nil)
        try staged.commit()

        #expect(try Data(contentsOf: target) == Data("staged\n".utf8))
        // The temp was renamed onto the destination, thus it no longer exists.
        #expect(!FileManager.default.fileExists(atPath: staged.temporaryURL.path))
    }

    @Test func discardRemovesTempAndLeavesDestinationUntouched() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        try Data("original\n".utf8).write(to: target)

        let staged = try AtomicWriter.stage(Data("staged\n".utf8), to: target)
        staged.discard()

        #expect(!FileManager.default.fileExists(atPath: staged.temporaryURL.path))
        #expect(try Data(contentsOf: target) == Data("original\n".utf8))
    }

    @Test func twoStagedWritesCommitIndependentlyLeavingUncommittedDestinationsUntouched() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let first = root.appendingPathComponent("first.txt")
        let second = root.appendingPathComponent("second.txt")
        try Data("first-original\n".utf8).write(to: first)
        try Data("second-original\n".utf8).write(to: second)

        let stagedFirst = try AtomicWriter.stage(Data("first-new\n".utf8), to: first)
        let stagedSecond = try AtomicWriter.stage(Data("second-new\n".utf8), to: second)

        // Neither destination changes while both are only staged.
        #expect(try Data(contentsOf: first) == Data("first-original\n".utf8))
        #expect(try Data(contentsOf: second) == Data("second-original\n".utf8))

        try stagedFirst.commit()
        // Committing the first leaves the second's destination untouched.
        #expect(try Data(contentsOf: first) == Data("first-new\n".utf8))
        #expect(try Data(contentsOf: second) == Data("second-original\n".utf8))

        try stagedSecond.commit()
        #expect(try Data(contentsOf: second) == Data("second-new\n".utf8))
    }

    @Test func discardAfterCommitIsANoOpThatDoesNotThrow() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")

        let staged = try AtomicWriter.stage(Data("staged\n".utf8), to: target)
        try staged.commit()
        // Idempotent: a discard after a commit, and a second discard, neither
        // throws nor disturbs the committed destination.
        staged.discard()
        staged.discard()

        #expect(try Data(contentsOf: target) == Data("staged\n".utf8))
    }

    /// The fixed order of the race: the destination is absent at the stage,
    /// another writer makes it, and then the commit comes.
    @Test func exclusiveCommitKeepsAFileMadeAfterTheStage() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        let staged = try AtomicWriter.stage(Data("staged\n".utf8), to: target)
        try Data("other writer\n".utf8).write(to: target)

        #expect(throws: AtomicWriter.DestinationExistsError.self) {
            try staged.commit(existingFile: .refused)
        }

        #expect(try Data(contentsOf: target) == Data("other writer\n".utf8))
    }

    @Test func refusedExclusiveWriteLeavesNoTempFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        try Data("original\n".utf8).write(to: target)

        #expect(throws: AtomicWriter.DestinationExistsError.self) {
            try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused)
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["file.txt"])
    }

    @Test func exclusiveWriteMakesAFileAtAFreePath() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")

        try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused)

        #expect(try Data(contentsOf: target) == Data("new\n".utf8))
    }

    // MARK: A filesystem with no exclusive rename and no exchange

    /// The permissions of a staged file, which the new file must have.
    private static let stagedPermissions = 0o640

    @Test func anExclusiveWriteWithNoExclusiveRenameMakesTheFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")

        try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused, steps: .withNoRenameFlags)

        #expect(try Data(contentsOf: target) == Data("new\n".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["file.txt"])
    }

    @Test func anExclusiveWriteWithNoExclusiveRenameGivesTheNormalPermissions() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let normal = root.appendingPathComponent("normal.txt")
        let target = root.appendingPathComponent("file.txt")
        try AtomicWriter.write(Data("new\n".utf8), to: normal, existingFile: .refused)

        try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused, steps: .withNoRenameFlags)

        #expect(TestSupport.permissionBits(target.path) == TestSupport.permissionBits(normal.path))
    }

    @Test func aCommitWithNoExclusiveRenameKeepsThePropertiesOfTheStagedFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        let staged = try AtomicWriter.stage(Data("new\n".utf8), to: target)
        try FileManager.default.setAttributes(
            [.posixPermissions: Self.stagedPermissions], ofItemAtPath: staged.temporaryURL.path)
        let attribute = "com.example.test"
        #expect(setxattr(staged.temporaryURL.path, attribute, "v", 1, 0, 0) == 0)

        try staged.commit(existingFile: .refused, steps: .withNoRenameFlags)

        #expect(TestSupport.permissionBits(target.path) == Self.stagedPermissions)
        #expect(getxattr(target.path, attribute, nil, 0, 0, 0) == 1)
    }

    /// The fixed order of the race: the destination is absent at the stage,
    /// another writer makes it, and then the commit comes.
    @Test func aCommitWithNoExclusiveRenameKeepsAFileMadeAfterTheStage() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        let staged = try AtomicWriter.stage(Data("staged\n".utf8), to: target)
        try Data("other writer\n".utf8).write(to: target)

        #expect(throws: AtomicWriter.DestinationExistsError.self) {
            try staged.commit(existingFile: .refused, steps: .withNoRenameFlags)
        }

        #expect(try Data(contentsOf: target) == Data("other writer\n".utf8))
    }

    @Test func aRefusedWriteWithNoExclusiveRenameLeavesNoTempFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        try Data("original\n".utf8).write(to: target)

        #expect(throws: AtomicWriter.DestinationExistsError.self) {
            try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused, steps: .withNoRenameFlags)
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["file.txt"])
    }

    @Test func aWriteThatFailsWithNoExclusiveRenameLeavesNoFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        var steps = AtomicWriter.RenameSteps.withNoRenameFlags
        // The disk is full after the first byte.
        steps.copy = { _, destination in
            Darwin.write(destination, "n", 1) == 1 ? ENOSPC : EIO
        }

        #expect(throws: AtomicWriteError.self) {
            try AtomicWriter.write(
                Data("new\n".utf8), to: root.appendingPathComponent("file.txt"), existingFile: .refused, steps: steps)
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    /// The source cannot be removed after the copy, and the copy has the same
    /// flag as the source.
    @Test func aCommitWhoseTemporaryFileStaysLeavesNoFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        let staged = try AtomicWriter.stage(Data("new\n".utf8), to: target)
        #expect(TestSupport.setImmutable(staged.temporaryURL.path, to: true))
        defer { TestSupport.setImmutable(staged.temporaryURL.path, to: false) }

        #expect(throws: AtomicWriteError.self) {
            try staged.commit(existingFile: .refused, steps: .withNoRenameFlags)
        }

        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func anExchangeWithNoAtomicExchangePutsEachFileAtThePathOfTheOther() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let first = root.appendingPathComponent("first.txt")
        let second = root.appendingPathComponent("second.txt")
        try Data("first\n".utf8).write(to: first)
        try Data("second\n".utf8).write(to: second)

        try AtomicWriter.exchange(first, with: second, steps: .withNoRenameFlags)

        #expect(try Data(contentsOf: first) == Data("second\n".utf8))
        #expect(try Data(contentsOf: second) == Data("first\n".utf8))
        #expect(TestSupport.temporaryFileLeftovers(in: root).isEmpty)
    }

    @Test func anExchangeWithNoAtomicExchangeThatFailsPutsTheFileBack() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let second = root.appendingPathComponent("second.txt")
        try Data("second\n".utf8).write(to: second)

        #expect(throws: AtomicWriteError.self) {
            try AtomicWriter.exchange(
                root.appendingPathComponent("absent.txt"), with: second, steps: .withNoRenameFlags)
        }

        #expect(try Data(contentsOf: second) == Data("second\n".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["second.txt"])
    }

    // MARK: A cleanup that fails, and the file of another writer

    @Test func aNewFileThatCannotBeRemovedIsInTheError() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        defer { TestSupport.setImmutable(target.path, to: false) }

        let error = #expect(throws: AtomicWriteError.self) {
            try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused, steps: .withNewFileThatStays)
        }

        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(error?.leftFiles == [.newFile(at: target)])
        #expect(error?.description.contains(target.path) == true)
    }

    @Test func aTemporaryFileThatCannotBeRemovedIsInTheError() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        defer { TestSupport.unlockTemporaryFileLeftovers(in: root) }

        let error = #expect(throws: AtomicWriteError.self) {
            try AtomicWriter.write(
                Data("new\n".utf8), to: target, steps: .withTemporaryFileThatStays(for: target.path))
        }

        let temporaryFile = try #require(TestSupport.temporaryFileLeftovers(in: root).first)
        #expect(error?.leftFiles.map(\.url.lastPathComponent) == [temporaryFile])
    }

    /// The order: the exclusive step makes the file, another writer replaces
    /// it, and then the disk is full.
    @Test func aWriteThatFailsKeepsAFileThatReplacedTheNewFile() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        var steps = AtomicWriter.RenameSteps.withNoRenameFlags
        steps.copy = { _, destination in
            Darwin.write(destination, "n", 1) == 1 && target.replaceByAnotherWriter() ? ENOSPC : EIO
        }

        let error = #expect(throws: AtomicWriteError.self) {
            try AtomicWriter.write(Data("new\n".utf8), to: target, existingFile: .refused, steps: steps)
        }

        #expect(try Data(contentsOf: target) == URL.otherWriterData)
        #expect(error?.leftFiles.isEmpty == true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["file.txt"])
    }

    /// The files of an exchange, and the calls of the file system for it.
    private struct Exchange {
        /// The folder.
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")

        /// The staged file.
        var source: URL { root.appendingPathComponent("source.txt") }

        /// The file that the exchange replaces.
        var destination: URL { root.appendingPathComponent("file.txt") }

        /// Makes the two files.
        init() throws {
            try Data("new\n".utf8).write(to: source)
            try Data("original\n".utf8).write(to: destination)
        }

        /// Runs the exchange, which must fail, and reads the file that the
        /// error gives as the original.
        ///
        /// - Parameter steps: the calls of the file system.
        /// - Returns: the reason and the files of the error, and the bytes of
        ///   the original.
        func failure(
            steps: AtomicWriter.RenameSteps
        ) throws -> (reason: String, leftFiles: [AtomicWriter.LeftFile], original: Data?) {
            let error = #expect(throws: AtomicWriteError.self) {
                try AtomicWriter.exchange(source, with: destination, steps: steps)
            }
            let leftFiles = error?.leftFiles ?? []
            let original = leftFiles.compactMap { file -> URL? in
                guard case .original(of: destination, let url) = file else { return nil }
                return url
            }.first
            return (error?.writeFailureReason() ?? "", leftFiles, try original.map { try Data(contentsOf: $0) })
        }
    }

    @Test func anExchangeSaysWhereTheOriginalIsWhenAnotherWriterTakesThePath() throws {
        let exchange = try Exchange()
        let destination = exchange.destination
        var steps = AtomicWriter.RenameSteps.withNoRenameFlags
        // Another writer makes the file directly after the first rename.
        steps.rename = { [rename = steps.rename] source, target, flags in
            let code = rename(source, target, flags)
            if flags == 0, source == destination { return destination.replaceByAnotherWriter() ? code : EIO }
            return code
        }

        let failure = try exchange.failure(steps: steps)

        #expect(failure.original == Data("original\n".utf8))
        #expect(try Data(contentsOf: destination) == URL.otherWriterData)
    }

    @Test func anExchangeSaysWhereTheOriginalIsWhenTheUndoFails() throws {
        let exchange = try Exchange()
        let source = exchange.source
        var steps = AtomicWriter.RenameSteps.withNoRenameFlags
        // The third rename and its undo go to the source.
        steps.rename = { [rename = steps.rename] from, target, flags in
            flags == 0 && target == source ? EIO : rename(from, target, flags)
        }

        let failure = try exchange.failure(steps: steps)

        #expect(failure.original == Data("original\n".utf8))
        #expect(failure.leftFiles.contains(.newFile(at: exchange.destination)))
        #expect(failure.reason.contains("the undo failed: could not replace \(source.path)"))
    }

    @Test func theUndoOfAnExchangeKeepsTheFileOfAnotherWriter() throws {
        let exchange = try Exchange()
        let (source, destination) = (exchange.source, exchange.destination)
        var steps = AtomicWriter.RenameSteps.withNoRenameFlags
        // Another writer replaces the new file, and then the third rename fails.
        steps.rename = { [rename = steps.rename] from, target, flags in
            guard flags == 0, target == source, from != destination else { return rename(from, target, flags) }
            return destination.replaceByAnotherWriter() ? EIO : ENOTSUP
        }

        let failure = try exchange.failure(steps: steps)

        #expect(failure.original == Data("original\n".utf8))
        #expect(try Data(contentsOf: destination) == URL.otherWriterData)
    }

    @Test func stagePreservesPermissionBitsThroughCommit() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("script.sh")
        try Data("#!/bin/sh\n".utf8).write(to: target)
        try FileManager.default.setAttributes(
            [.posixPermissions: Self.executableFileMode], ofItemAtPath: target.path)

        let staged = try AtomicWriter.stage(Data("#!/bin/sh\necho hi\n".utf8), to: target)
        // The staged value records the destination's bits, thus the staging
        // contract is visible before the commit.
        #expect(staged.permissionBits == mode_t(Self.executableFileMode))
        try staged.commit()

        #expect(
            TestSupport.permissionBits(target.path) == Self.executableFileMode,
            "staging over an executable file must keep its mode")
    }

    @Test func stageCleansUpTempWhenWriteFails() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let readOnlyDirectory = root.appendingPathComponent("readonly", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnlyDirectory, withIntermediateDirectories: true)
        // A directory without write bits cannot receive a new temp file, thus
        // the staged write fails. The teardown restores the write bits, thus
        // the operating system can reclaim the tree.
        try FileManager.default.setAttributes(
            [.posixPermissions: Self.readOnlyDirectoryMode], ofItemAtPath: readOnlyDirectory.path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: Self.writableDirectoryMode], ofItemAtPath: readOnlyDirectory.path)
        }

        let target = readOnlyDirectory.appendingPathComponent("file.txt")
        #expect(throws: (any Error).self) {
            try AtomicWriter.stage(Data("data\n".utf8), to: target)
        }

        // No temporary file stays behind in the read-only directory.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: readOnlyDirectory.path)
        #expect(leftovers.isEmpty, "a failed stage must leave no temp file behind, found: \(leftovers)")
    }

    // MARK: Line-ending detection

    @Test func detectsLineFeedEndings() {
        #expect(AtomicWriter.detectLineEnding(in: "a\nb\nc\n") == .lineFeed)
    }

    @Test func detectsCarriageReturnLineFeedEndings() {
        #expect(AtomicWriter.detectLineEnding(in: "a\r\nb\r\n") == .carriageReturnLineFeed)
    }

    @Test func detectsCarriageReturnEndings() {
        #expect(AtomicWriter.detectLineEnding(in: "a\rb\r") == .carriageReturn)
    }

    @Test func detectsMixedEndings() {
        #expect(AtomicWriter.detectLineEnding(in: "a\r\nb\nc\r") == .mixed)
    }

    @Test func detectsNoEndingsWhenUnterminated() {
        #expect(AtomicWriter.detectLineEnding(in: "no terminator") == nil)
    }

    // MARK: Encoding detection and re-encode

    @Test func decodesPlainUTF8() throws {
        let decoded = try #require(AtomicWriter.decode(Data("hello\n".utf8)))
        #expect(decoded.encoding == .utf8)
        #expect(decoded.text == "hello\n")
    }

    @Test func decodesUTF8WithByteOrderMarkStrippingTheMark() throws {
        var bytes = Data(Self.utf8ByteOrderMark)
        bytes.append(Data("hello\n".utf8))
        let decoded = try #require(AtomicWriter.decode(bytes))

        #expect(decoded.encoding == .utf8WithByteOrderMark)
        #expect(decoded.text == "hello\n", "the byte-order mark must be stripped from the decoded text")
    }

    @Test func rejectsUndecodableBytes() {
        #expect(AtomicWriter.decode(Self.invalidUTF8Bytes) == nil)
    }

    @Test func plainUTF8RoundTripsThroughEncode() throws {
        let original = Data("re-encoded\n".utf8)
        let decoded = try #require(AtomicWriter.decode(original))
        #expect(AtomicWriter.encode(decoded.text, as: decoded.encoding) == original)
    }

    @Test func byteOrderMarkedUTF8RoundTripsThroughEncode() throws {
        var original = Data(Self.utf8ByteOrderMark)
        original.append(Data("re-encoded\n".utf8))
        let decoded = try #require(AtomicWriter.decode(original))
        #expect(AtomicWriter.encode(decoded.text, as: decoded.encoding) == original)
    }

    // MARK: Best-effort decoded read

    @Test func decodedTextReturnsTheTextOfAUTF8File() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("file.txt")
        try Data("captured\n".utf8).write(to: target)

        #expect(AtomicWriter.decodedText(at: target) == "captured\n")
    }

    @Test func decodedTextReturnsNilForAMissingFile() {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("absent.txt")

        #expect(AtomicWriter.decodedText(at: target) == nil)
    }

    @Test func decodedTextReturnsNilForUndecodableBytes() throws {
        let root = TestSupport.makeTemporaryDirectory(named: "AtomicWriterTests")
        let target = root.appendingPathComponent("binary.bin")
        try Self.invalidUTF8Bytes.write(to: target)

        #expect(AtomicWriter.decodedText(at: target) == nil)
    }
}

extension AtomicWriter.RenameSteps {
    /// The calls of a filesystem that has only the plain rename, as exFAT and
    /// FAT: a rename with a flag gives `ENOTSUP`.
    static let withNoRenameFlags = AtomicWriter.RenameSteps(
        rename: { source, destination, flags in
            flags == 0 ? system.rename(source, destination, flags) : ENOTSUP
        },
        copy: system.copy,
        changeFlags: system.changeFlags)

    /// The calls of a filesystem that has only the plain rename, where the new
    /// file of a write that fails stays: the copy gives the file a flag that
    /// refuses its removal, the disk is full, and the flag cannot be cleared.
    static let withNewFileThatStays = AtomicWriter.RenameSteps(
        rename: withNoRenameFlags.rename,
        copy: { _, destination in fchflags(destination, UInt32(UF_IMMUTABLE)) == 0 ? ENOSPC : EIO },
        changeFlags: { _, _ in EPERM })

    /// The calls of the system, where a file that a step replaces or removes
    /// gets a flag that refuses its removal, after the rename of the step.
    static let withKeptFilesThatStay = AtomicWriter.RenameSteps(
        rename: { source, target, flags in
            if let code = system.rename(source, target, flags) { return code }
            if flags == UInt32(RENAME_EXCL) { return nil }
            let kept = flags == UInt32(RENAME_SWAP) ? source : target
            return TestSupport.setImmutable(kept.path, to: true) ? nil : EIO
        },
        copy: system.copy,
        changeFlags: system.changeFlags)

    /// The calls of the system, where something is at the destination of each
    /// rename, and the temporary file gets a flag that refuses its removal.
    static let withTakenPathAndTemporaryFileThatStays = AtomicWriter.RenameSteps(
        rename: { source, _, _ in TestSupport.setImmutable(source.path, to: true) ? EEXIST : EIO },
        copy: system.copy,
        changeFlags: system.changeFlags)

    /// The calls of the system, where the rename onto one path fails, and the
    /// temporary file gets a flag that refuses its removal.
    ///
    /// - Parameter path: the path.
    /// - Returns: the calls.
    static func withTemporaryFileThatStays(for path: String) -> AtomicWriter.RenameSteps {
        var steps = system
        steps.rename = { source, target, flags in
            guard target.path == path else { return system.rename(source, target, flags) }
            return TestSupport.setImmutable(source.path, to: true) ? ENOSPC : EIO
        }
        return steps
    }
}

extension URL {
    /// The bytes of the file of another writer.
    static let otherWriterData = Data("other writer\n".utf8)

    /// Does the work of another writer: puts a new file at the path with a
    /// rename, as an atomic write does.
    ///
    /// - Returns: `true` when the file is there.
    func replaceByAnotherWriter() -> Bool {
        (try? Self.otherWriterData.write(to: self, options: .atomic)) != nil
    }
}
