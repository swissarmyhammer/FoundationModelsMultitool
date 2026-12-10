// `FileNamesTests` — the alias table of the noun `file` has each alias at each
// position (TestudoApp D250, D251), and no caller loses a name (D86).

import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Tests for the content of ``FileNames``.
///
/// The verbs of `tools.files` read the table, so the full table is text here:
/// an alias or a position that is only in the table, or only in this file, is
/// a failure. The `files` endpoint reads no alias: GraphQL is strict.
@Suite("FileNamesTests")
struct FileNamesTests {

    /// The table of the noun `file`.
    private static let expectedTable = NounAliasTable(
        singular: "file", plural: "files",
        verbs: [
            "list": ["all", "ls", "dir", "listDir", "listDirectory", "readDir", "lsDir", "listFolder", "allFiles"],
            "search": ["find"],
            "show": ["get", "read", "cat", "view", "open", "readFile", "readText", "getFile"],
            "add": ["create", "new", "write", "save", "saveFile"],
            "edit": ["update", "change"],
            "remove": ["delete", "rm", "del", "unlink", "erase"],
            "glob": ["find", "findFiles", "listFiles"],
            "grep": ["search", "rg", "findText", "searchText", "searchFiles"],
            "makeDirectory": ["mkdir", "makeDir", "createDirectory", "createDir", "newDirectory"],
            "removeDirectory": ["rmdir", "removeDir", "deleteDirectory", "deleteDir"],
            "tag": ["label"],
            "untag": ["unlabel"],
        ],
        parameters: [
            "path": [
                "file", "filePath", "filename", "pathname", "dir", "directory", "folder", "dirpath", "id", "fileId",
                "fileID",
            ],
            "content": ["text"],
            "tags": ["tag"],
            "pattern": ["expression", "query", "regex", "regexp", "search"],
            "find": ["oldText", "oldString", "old", "search", "from", "before", "original"],
            "replace": ["newText", "newString", "new", "to", "after", "replacement"],
        ],
        operationParameters: ["list": ["limit": ["first"], "cursor": ["after"]]])

    @Test("the table has each alias at each position, and no other alias")
    func theTableHasEachAlias() {
        let table = FileNames.file

        #expect(table.verbs == Self.expectedTable.verbs)
        #expect(table.parameters == Self.expectedTable.parameters)
        #expect(table.operationParameters == Self.expectedTable.operationParameters)
        #expect(table == Self.expectedTable)
    }

    /// The names that call each verb with and with no group, as the preamble
    /// of `tools` reads them. The long form of a verb of the tool, its verb and
    /// its noun (`readFile`, `listFiles`, `searchFiles`), is no name of it.
    private static let expectedVerbs: [String: Set<String>] = [
        "files.read": [
            "show", "get", "cat", "view", "open", "readText", "getFile", "showFile", "catFile", "viewFile",
            "openFile", "readTextFile",
        ],
        "files.write": ["save", "saveFile", "addFile", "createFile", "newFile"],
        "files.edit": ["updateFile", "changeFile", "patch", "patchFiles"],
        "files.list": ["ls", "dir", "listDir", "listDirectory", "readDir", "lsDir", "listFolder"],
        "files.search": [
            "find", "findFiles", "glob", "globFiles", "matchFiles", "grep", "grepFiles", "rg", "findText",
            "searchText",
        ],
        "files.trash": [
            "remove", "delete", "rm", "del", "unlink", "erase", "removeFile", "deleteFile", "rmFile", "delFile",
            "unlinkFile", "eraseFile", "rmdir", "removeDir", "deleteDirectory", "deleteDir", "removeFolder",
            "removeDirectory",
        ],
    ]

    /// The names that call a verb only in the group `files`.
    private static let expectedGroupVerbs: [String: Set<String>] = [
        "files.write": ["add", "create", "new"], "files.edit": ["update", "change"], "files.list": ["all", "allFiles"],
    ]

    @Test("each verb of the files has its other names, and no more")
    func eachVerbHasItsNames() {
        let rows = VerbSynonyms.rows.filter { $0.path.hasPrefix("files.") }

        #expect(Dictionary(uniqueKeysWithValues: rows.map { ($0.path, $0.verbs) }) == Self.expectedVerbs)
        #expect(
            Dictionary(uniqueKeysWithValues: rows.filter { !$0.groupVerbs.isEmpty }.map { ($0.path, $0.groupVerbs) })
                == Self.expectedGroupVerbs)
        #expect(!rows.map(\.binds).contains(false))
    }
}
