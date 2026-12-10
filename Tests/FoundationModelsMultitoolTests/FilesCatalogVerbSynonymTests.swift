// `FilesCatalogVerbSynonymTests` — the verbs of the catalog contract for the
// `file` noun call the verbs of `tools.files` that do the same work
// (TestudoApp D250 (b), D251): `addFile` is `write`, `editFile` is `edit`, and
// `removeFile` is `delete`. The `files` GraphQL endpoint takes the same names
// as aliases of its mutations.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite("FilesCatalogVerbSynonymTests", .ownsTemporaryDirectories)
struct FilesCatalogVerbSynonymTests {

    /// Each catalog verb of the `file` noun, with the path of the verb that
    /// does its work.
    private static let catalogVerbs = [
        ("addFile", "files.write"), ("editFile", "files.edit"), ("removeFile", "files.delete"),
    ]

    @Test("each catalog verb of the file noun names the files verb that does its work", arguments: catalogVerbs)
    func eachCatalogVerbNamesItsVerb(name: String, path: String) {
        #expect(VerbSynonyms.row(for: name)?.path == path)
    }

    @Test("tools.files.editFile runs the edit verb")
    func editFileRunsEdit() async throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesCatalogVerbs"))
        try Data("hello\n".utf8).write(to: root.appendingPathComponent("a.txt"))
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()

        _ = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: #"return await tools.files.editFile({ path: "a.txt", find: ["hello"], replace: ["bye"] });"#))

        #expect(try String(contentsOf: root.appendingPathComponent("a.txt"), encoding: .utf8) == "bye\n")
    }
}
