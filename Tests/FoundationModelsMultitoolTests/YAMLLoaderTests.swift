import Testing

@testable import FoundationModelsMultitool

/// The YAML reader of the semantic diff: what it refuses, and what it reads.
@Suite("YAMLLoaderTests")
struct YAMLLoaderTests {

    /// The levels of aliases of the document with many expansions. Each level
    /// names the level before it two times, thus the expansions double at each
    /// level, and they pass 100 times the count of events (the limit that
    /// serde_yaml_ng has and this loader does not).
    private static let aliasLevelCount = 14

    /// A document whose aliases expand far more than 100 times its events.
    private static var aliasHeavyDocument: String {
        var lines = ["l0: &l0 [x]"]
        for level in 1...aliasLevelCount {
            lines.append("l\(level): &l\(level) [*l\(level - 1), *l\(level - 1)]")
        }
        return lines.joined(separator: "\n")
    }

    @Test("a document whose aliases expand more than 100 times its events is read")
    func manyAliasExpansionsAreRead() throws {
        _ = try YAMLLoader.value(of: Self.aliasHeavyDocument)
    }

    @Test("a nesting deeper than the guard against a crash is refused")
    func aTooDeepNestingIsRefused() {
        let text = String(repeating: "[", count: YAMLLoader.recursionLimit + 1)
        #expect(throws: YAMLLoadError.self) { try YAMLLoader.value(of: text) }
    }
}
