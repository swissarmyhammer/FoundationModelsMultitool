// `MCPSecretFixtures` — the shared Keychain ports and storage of the MCP
// server tests that ask for secrets: a port that records each value, a port
// that gives the first secret and then declines or fails, and a storage
// whose each save fails.

import Foundation
import Synchronization

@testable import FoundationModelsMultitool

/// The shared Keychain ports and storage of the MCP server tests.
enum MCPSecretFixtures {
    /// A secret value that no stored text may hold.
    static let token = "s3cr3t-t0ken-value"

    /// The Keychain port of a test: it records each stored value, and
    /// answers each request with a fixed answer.
    final class RecordingSecrets: MCPServerSecrets {
        /// The value of each stored Keychain item, by its name.
        let stored = Mutex<[String: String]>([:])

        /// True when the user gives each requested secret.
        let userGives: Bool

        /// Makes a port.
        ///
        /// - Parameter userGives: True when the user gives each requested
        ///   secret.
        init(userGives: Bool = true) {
            self.userGives = userGives
        }

        /// Records the value and gives the reference of the name scheme.
        func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String {
            stored.withLock { $0[key.keychainItemName(server: server)] = value }
            return key.keychainReference(server: server)
        }

        /// Gives the reference of the name scheme, or `nil` for a decline.
        func request(server: String, key: MCPSecretKey) async throws -> String? {
            guard userGives else {
                return nil
            }
            stored.withLock { $0[key.keychainItemName(server: server)] = MCPSecretFixtures.token }
            return key.keychainReference(server: server)
        }
    }

    /// The value that ``OneAnswerSecrets`` stores for the first question.
    static let newSecret = "new-secret-of-the-server"

    /// A Keychain port that gives the first secret that it is asked for, and
    /// declines each later one, or fails at each later one: the user gives
    /// one value and then stops, or the question then fails.
    final class OneAnswerSecrets: MCPServerSecrets {
        /// What the port does with each question after the first.
        enum LaterQuestion: Sendable {
            /// The user declines it.
            case declined

            /// The question throws ``QuestionFailed``.
            case failed
        }

        /// The error of a later question that fails.
        struct QuestionFailed: Error {}

        /// The port that keeps each value.
        let kept: RecordingSecrets

        /// What the port does with each question after the first.
        private let later: LaterQuestion

        /// The count of questions so far.
        private let questions = Mutex(0)

        /// Makes the port.
        ///
        /// - Parameters:
        ///   - kept: The port that keeps each value.
        ///   - later: What the port does with each question after the
        ///     first. The default is a decline.
        init(keeping kept: RecordingSecrets, then later: LaterQuestion = .declined) {
            self.kept = kept
            self.later = later
        }

        /// Stores the value in ``kept``.
        func store(_ value: String, server: String, key: MCPSecretKey) async throws -> String {
            try await kept.store(value, server: server, key: key)
        }

        /// Stores the new secret for the first question, and declines or
        /// fails each later question.
        func request(server: String, key: MCPSecretKey) async throws -> String? {
            let isFirst = questions.withLock { count in
                defer { count += 1 }
                return count == 0
            }
            guard isFirst else {
                return try answerLater()
            }
            return try await kept.store(MCPSecretFixtures.newSecret, server: server, key: key)
        }

        /// The answer to a question after the first.
        ///
        /// - Returns: `nil`, for a decline.
        /// - Throws: ``QuestionFailed`` when the later questions fail.
        private func answerLater() throws -> String? {
            switch later {
            case .declined: nil
            case .failed: throw QuestionFailed()
            }
        }
    }

    /// A storage whose each save fails.
    struct FailingSaveStorage: MCPServerStorage {
        /// The default error of each save.
        struct SaveFailed: Error {}

        /// The servers that each load gives. The default is no server.
        var servers: [MCPServerEntry] = []

        /// The error of each save. The default is ``SaveFailed``.
        var error: any Error = SaveFailed()

        /// Gives ``servers``.
        func loadServers() async throws -> [MCPServerEntry] {
            servers
        }

        /// Throws ``error``.
        func saveServers(_ servers: [MCPServerEntry]) async throws {
            throw error
        }
    }
}
