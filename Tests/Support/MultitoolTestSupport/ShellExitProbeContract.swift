// `ShellExitProbeContract` — the names that the `ShellExitProbe` executable
// and `ShellExitRaceTests` share, and the one listing of the open descriptors
// of a process.
//
// The probe writes its result line, and the test reads it. The two sides
// read the same constants here, thus they cannot drift. The listing of the
// open descriptors serves the probe, which counts them, and the suites that
// look for an open file below a folder.
//
// The file does not import `Testing`, as `RunOutput` does not: the probe
// links this target and runs outside a test bundle.

import Foundation

/// The names that the probe and its test share.
enum ShellExitProbeContract {
    /// The product name of the probe executable, as `Package.swift` declares
    /// it.
    static let executableName = "ShellExitProbe"

    /// The result line of a late run that the exit gate refused.
    static let refusedLine = "REFUSED"

    /// The result line of a held run that spawned during the exit, after
    /// each exit handler ran.
    static let heldLine = "HELD RUN RELEASED"

    /// What the probe does before and during its exit. The test gives the raw
    /// value as the one argument of the probe.
    enum Mode: String, CaseIterable, Sendable {
        /// Counts the descriptors of each path of a run, and then starts one
        /// more run after each exit handler.
        case lateRun = "late-run"

        /// Holds an admitted run before its spawn, and lets it go on at the
        /// start of the exit.
        case heldRun = "held-run"

        /// The error of arguments that name no mode.
        struct Unknown: Error, CustomStringConvertible {
            /// The arguments of the process.
            let arguments: [String]

            /// The arguments, and the names of the modes.
            var description: String {
                "no mode in \(arguments); the modes are \(Mode.allCases.map(\.rawValue))"
            }
        }

        /// Reads the mode from the arguments of the process: the last one
        /// names it.
        ///
        /// - Parameter arguments: The arguments of the process, its path first.
        /// - Throws: ``Unknown`` when the last argument names no mode.
        init(arguments: [String]) throws {
            guard let mode = arguments.last.flatMap(Mode.init(rawValue:)) else { throw Unknown(arguments: arguments) }
            self = mode
        }
    }
}

/// The open descriptors of this process.
enum OpenDescriptors {
    /// The error of a listing that the system refused.
    struct ListingFailed: Error, CustomStringConvertible {
        /// The error of the listing.
        let underlying: any Error

        /// The reason of the system.
        var description: String { "the open descriptors could not be listed: \(underlying)" }
    }

    /// The folder in which the system shows one entry for each open
    /// descriptor of the process that reads it (`fd(4)`).
    private static let descriptorFolder = "/dev/fd"

    /// Each open descriptor of this process.
    ///
    /// The listing opens one descriptor of its own while it reads the
    /// folder. That descriptor is in the result too, thus two listings in a
    /// process that opened and closed nothing between them give the same
    /// count.
    ///
    /// - Returns: The descriptors.
    /// - Throws: ``ListingFailed`` when the system refuses the listing.
    static func list() throws -> [Int32] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: descriptorFolder).compactMap(Int32.init)
        } catch {
            throw ListingFailed(underlying: error)
        }
    }
}
