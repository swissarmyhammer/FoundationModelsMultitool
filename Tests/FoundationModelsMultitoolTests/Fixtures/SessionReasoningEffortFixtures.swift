import Foundation
import ULID

@testable import FoundationModelsMultitool

/// The error of a fake ``SessionReasoningEffortHost``.
struct ReasoningEffortHostFailure: Error, CustomStringConvertible {
    /// The text of the failure.
    let description: String
}

/// One call of ``RecordingReasoningEffortHost/setReasoningEffort(_:of:)``: what the edit asked the host
/// to store.
struct ReasoningEffortSetCall: Equatable, Sendable {
    /// The session of the call.
    let session: ULID

    /// The effort as the edit gave it, before the host normalized it.
    let effort: String
}

/// A fake ``SessionReasoningEffortHost``: it keeps one effort for each session, records each call of the
/// set, and normalizes each value that it stores to lower case with no space around it, as a real host
/// can, so that a case sees that the answer carries the stored value and not the value that it gave.
actor RecordingReasoningEffortHost: SessionReasoningEffortHost {
    /// The effort of each session that has one.
    private(set) var efforts: [ULID: String]

    /// Each call of the set, the oldest first.
    private(set) var setCalls: [ReasoningEffortSetCall] = []

    /// The failure of each set, or `nil` when the host stores the value.
    private let setFailure: ReasoningEffortHostFailure?

    /// The failure of each read, or `nil` when the host reads the value.
    private let readFailure: ReasoningEffortHostFailure?

    /// Makes the host.
    ///
    /// - Parameters:
    ///   - efforts: The effort of each session before the case. The default is none.
    ///   - setFailure: The failure of each set. The default is none.
    ///   - readFailure: The failure of each read. The default is none.
    init(
        efforts: [ULID: String] = [:], setFailure: ReasoningEffortHostFailure? = nil,
        readFailure: ReasoningEffortHostFailure? = nil
    ) {
        self.efforts = efforts
        self.setFailure = setFailure
        self.readFailure = readFailure
    }

    /// The effort of a session now.
    ///
    /// - Parameter session: The session.
    /// - Returns: The effort, or `nil` when the host has none for it.
    /// - Throws: The read failure of the host.
    func reasoningEffort(of session: ULID) async throws -> String? {
        if let readFailure {
            throw readFailure
        }
        return efforts[session]
    }

    /// Records the call, and stores the normalized value.
    ///
    /// - Parameters:
    ///   - effort: The effort of the edit.
    ///   - session: The session.
    /// - Returns: The stored value.
    /// - Throws: The set failure of the host.
    func setReasoningEffort(_ effort: String, of session: ULID) async throws -> String {
        setCalls.append(ReasoningEffortSetCall(session: session, effort: effort))
        if let setFailure {
            throw setFailure
        }
        let stored = effort.trimmingCharacters(in: .whitespaces).lowercased()
        efforts[session] = stored
        return stored
    }
}
