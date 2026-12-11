// `LookalikeCrashTests` — two secret names of a call that Swift calls equal do
// not end the process (card ^1g46jpr).
//
// A test of this suite that fails does not fail a case: it ends the test
// process.

import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the secret names of a server.
@Suite("LookalikeCrashTests")
struct LookalikeCrashTests {
    @Test(
        "a secret name that a call gives two times has one reference",
        arguments: [["A", "A"], ["a\u{E9}", "ae\u{301}"], ["K", "\u{212A}"]])
    func aSecretNameTwoTimesHasOneReference(_ names: [String]) {
        let entry = MCPServerEntry(name: "server", transport: .stdio(command: "/bin/server", args: [], env: [:]))

        let references = entry.schemeReferences(of: names.map(MCPSecretKey.env))

        #expect(references.count == 1)
    }
}
