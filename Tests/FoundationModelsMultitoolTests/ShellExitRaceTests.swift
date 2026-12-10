// `ShellExitRaceTests` — a shell command that starts while its process exits
// is refused or completes its spawn first, and the process does not crash
// (task `^wang0ea`).
//
// A test in this process cannot exit this process. Thus the test starts the
// `ShellExitProbe` executable as a child process, one time for each mode of
// `ShellExitProbeContract.Mode` — see the header of the probe:
//
//   - `lateRun` starts a command from an `atexit` handler that runs after
//     each exit handler of swift-subprocess. Before its exit, the probe also
//     counts its open descriptors around one run on each path, because only a
//     process with no other work can count them.
//   - `heldRun` holds a run that the exit gate admitted before the exit, and
//     lets it go on from the first `atexit` handler. Its spawn then races the
//     exit handlers, and the gate must wait for it.
//
// The probe runs under Guard Malloc (`libgmalloc(3)`): each freed block of
// memory is unmapped, thus a read of the freed lock of the worker queue of
// swift-subprocess stops the probe with a signal. With the normal allocator
// that read finds a value that is not a lock, the lock call fails with no
// crash, and the run waits for ever on a queue that no thread reads. Guard
// Malloc thus makes the fault a crash, and not a wait with no end.

import Foundation
import Subprocess
import System
import Testing

@testable import MultitoolTestSupport

/// The test that starts a shell command while the process of the runner
/// exits.
@Suite("ShellExitRaceTests")
struct ShellExitRaceTests {

    /// The library of Guard Malloc, at the path `libgmalloc(3)` names.
    private static let guardMallocLibrary = "/usr/lib/libgmalloc.dylib"

    /// The environment variable that makes dyld load a library first.
    private static let insertLibrariesKey = "DYLD_INSERT_LIBRARIES"

    /// The line that the probe writes when each step of `mode` gave the
    /// expected result.
    ///
    /// - Parameter mode: The mode of the probe.
    /// - Returns: The line.
    private static func expectedLine(of mode: ShellExitProbeContract.Mode) -> String {
        switch mode {
        case .lateRun: ShellExitProbeContract.refusedLine
        case .heldRun: ShellExitProbeContract.heldLine
        }
    }

    /// The probe ends with status 0 and the line of its mode: the late run is
    /// refused with no new open descriptor, or the held run spawns before the
    /// exit handlers of the library, and each run before the exit leaves the
    /// count of the open descriptors as it found it.
    @Test(
        "a shell command that starts during the exit of its process does no harm, with no crash",
        arguments: ShellExitProbeContract.Mode.allCases)
    func aCommandDuringTheExitDoesNoHarm(mode: ShellExitProbeContract.Mode) async throws {
        let probe = try TestServerLocator.executableURL(named: ShellExitProbeContract.executableName)
        let insertKey = try #require(Environment.Key(rawValue: Self.insertLibrariesKey))

        // No limit on the output: the probe writes one line and ends by
        // itself, and Guard Malloc writes a few lines of its own.
        let result = try await Subprocess.run(
            .path(FilePath(probe.path)),
            arguments: [mode.rawValue],
            environment: .inherit.updating([insertKey: Self.guardMallocLibrary]),
            input: .none,
            output: .string(limit: .max),
            error: .string(limit: .max)
        )

        let line = (result.standardOutput ?? "").trimmingCharacters(in: .newlines)
        #expect(
            result.terminationStatus == .exited(0) && line == Self.expectedLine(of: mode),
            """
            The probe failed (\(result.terminationStatus)).
            stdout:
            \(result.standardOutput ?? "")
            stderr:
            \(result.standardError ?? "")
            """)
    }
}
