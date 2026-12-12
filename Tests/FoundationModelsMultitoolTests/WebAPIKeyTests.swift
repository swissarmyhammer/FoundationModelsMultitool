import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Tests for `WebAPIKey`: where the key value comes from.
///
/// Each value here is an obvious test value, not a real key.
@Suite("WebAPIKey")
struct WebAPIKeyTests {
    /// The name of the environment variable that the `.environment` cases read.
    private let variable = "EXAMPLE_SEARCH_API_KEY"

    /// A key value that the tests resolve.
    private let secret = "test-secret-value-1234"

    @Test("a literal key resolves to its value in each environment")
    func literalResolvesToItsValue() {
        let key = WebAPIKey.literal(secret)
        #expect(key.resolve(in: [:]) == secret)
        #expect(key.resolve(in: [variable: "other-value"]) == secret)
    }

    @Test("an environment key reads the dictionary at the time of the call")
    func environmentKeyReadsAtCallTime() {
        let key = WebAPIKey.environment(variable)
        #expect(key.resolve(in: [variable: "first-value"]) == "first-value")
        #expect(key.resolve(in: [variable: "second-value"]) == "second-value")
    }

    @Test("an environment key whose variable is missing resolves to nil")
    func missingVariableResolvesToNil() {
        let key = WebAPIKey.environment(variable)
        #expect(key.resolve(in: ["OTHER_VARIABLE": secret]) == nil)
    }

    @Test("an environment key whose variable is empty resolves to nil")
    func emptyVariableResolvesToNil() {
        let key = WebAPIKey.environment(variable)
        #expect(key.resolve(in: [variable: ""]) == nil)
    }

    @Test("an empty literal key resolves to nil")
    func emptyLiteralResolvesToNil() {
        #expect(WebAPIKey.literal("").resolve(in: [:]) == nil)
    }
}
