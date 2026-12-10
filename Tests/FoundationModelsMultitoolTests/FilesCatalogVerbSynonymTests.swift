// `FilesCatalogVerbSynonymTests` — the verbs of the catalog contract for the
// `file` noun call the verbs of `tools.files` that do the same work
// (TestudoApp D250 (b), D251): `addFile` is `write`, and `removeFile` is
// `trash`. `editFile` is the long form of `edit file`, and a long form is no
// alias (the coordinator, 2026-12-08), thus `updateFile` is the catalog name
// of `edit` that a snippet calls. The `files` GraphQL endpoint takes the same
// names as aliases of its mutations.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("FilesCatalogVerbSynonymTests", .ownsTemporaryDirectories)
struct FilesCatalogVerbSynonymTests {

    /// Each catalog verb of the `file` noun, with the path of the verb that
    /// does its work.
    private static let catalogVerbs = [
        ("addFile", "files.write"), ("updateFile", "files.edit"), ("removeFile", "files.trash"),
    ]

    @Test("each catalog verb of the file noun names the files verb that does its work", arguments: catalogVerbs)
    func eachCatalogVerbNamesItsVerb(name: String, path: String) {
        #expect(VerbSynonyms.row(for: name)?.path == path)
    }

    @Test("tools.files.updateFile runs the edit verb")
    func updateFileRunsEdit() async throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesCatalogVerbs"))
        try Data("hello\n".utf8).write(to: root.appendingPathComponent("a.txt"))
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()

        _ = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: #"return await tools.files.updateFile({ path: "a.txt", find: ["hello"], replace: ["bye"] });"#))

        #expect(try String(contentsOf: root.appendingPathComponent("a.txt"), encoding: .utf8) == "bye\n")
    }
}
