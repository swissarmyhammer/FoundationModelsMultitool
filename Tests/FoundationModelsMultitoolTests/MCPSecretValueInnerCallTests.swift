// `MCPSecretValueInnerCallTests` — the inner call check of a host does not see
// a secret value of a call inside a `runCode` snippet.
//
// The check of the host (`MultiTool.Builder.withInnerCallCheck(_:)`) gets the
// arguments of each call of a snippet before the call runs, and so before the
// door refuses a secret value of a model. The arguments that the check gets
// have the mark of `SecretArgumentPaths` in the place of each secret value.
//
// The fixtures are those of `MCPSecretValueRefusalTests`. No case reads a
// clock or waits for a time.

import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the redaction of the arguments that the inner call check of a host gets.
@Suite("MCPSecretValueInnerCallTests")
struct MCPSecretValueInnerCallTests {
    /// The fixtures of the refusal of a secret value.
    typealias Fixtures = MCPSecretValueRefusalTests

    /// The changes of a snippet that give a secret value to `tools.graphql` in a form that parses: in a literal and
    /// in the variables.
    static let changes: [Fixtures.Change] = [.addHeader, .updateEnv, .addHeaderInVariables]

    /// The arguments that the check of the host got.
    final class Seen: Sendable {
        /// The arguments of each call, as JSON, in order.
        let arguments = Mutex<[String]>([])
    }

    /// The arguments of each inner call that the check of the host got, as JSON.
    ///
    /// - Parameter change: The change that the snippet gives to `tools.graphql`.
    /// - Returns: The arguments.
    /// - Throws: An error of the mount or of the snippet.
    static func checkedArguments(of change: Fixtures.Change) async throws -> [String] {
        let seen = Seen()
        let setup = try Fixtures.Setup()
        let tools = try MultiTool.Builder(mode: .open).withOperationTool(noun: setup.tool.name, tool: setup.tool)
            .withInnerCallCheck { call in
                seen.arguments.withLock { $0.append(call.argumentsJSON) }
                return .allow
            }
            .buildRegistry().makeSessionTools(selection: nil)
        let runCode = try #require(tools.compactMap { tool in tool as? MultiTool }.first)
        _ = try await KeepingNoticeSink.withSession { _ in
            try await runCode.call(arguments: RunCodeArguments(code: change.graphQLSnippet))
        }
        return seen.arguments.withLock { $0 }
    }

    @Test("the inner call check of a host sees no secret value of tools.graphql", arguments: changes)
    func theInnerCallCheckSeesNoSecretValue(_ change: Fixtures.Change) async throws {
        let seen = try await Self.checkedArguments(of: change)

        #expect(!seen.isEmpty && !seen.joined().contains(Fixtures.token), "seen: \(seen)")
    }
}
