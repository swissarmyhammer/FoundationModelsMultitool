// `FileNamesTests` — the alias table of the noun `file` has each alias at each
// position (TestudoApp D250, D251), and no caller loses a name (D86).

import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Tests for the content of ``FileNames``.
///
/// The verbs of `tools.files` and the `files` endpoint read the table, so a
/// comparison of the two does not find an alias that goes out of it. Thus the
/// full table is text here: an alias or a position that is only in the table,
/// or only in this file, is a failure.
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
        operationParameters: ["list": ["limit": ["first"], "cursor": ["after"]]],
        rootFields: [
            "Query": [
                "files": ["listFiles", "allFiles", "tree", "fileTree"],
                "file": ["showFile", "getFile", "readFile", "catFile", "viewFile", "openFile", "readTextFile"],
                "diffs": ["changedFiles"],
                "diff": [],
                "glob": ["globFiles", "matchFiles"],
                "grep": ["grepFiles"],
                "cursor": [],
            ],
            "Mutation": [
                "addFile": ["createFile", "newFile", "writeFile", "saveFile", "write"],
                "updateFile": ["editFile", "changeFile", "edit"],
                "removeFile": ["deleteFile", "rmFile", "delFile", "unlinkFile", "eraseFile", "delete"],
                "patchFiles": ["patch"],
                "addFolder": ["makeDirectory"],
                "removeFolder": ["removeDirectory"],
            ],
            "Subscription": ["changes": ["fileChanges", "filesChanges"]],
        ],
        arguments: [
            "Query.file": ["id": idAliases],
            "Mutation.addFile": ["id": idAliases],
            "Mutation.updateFile": ["id": idAliases],
            "Mutation.trashFile": ["id": idAliases],
            "Subscription.changes": ["after": ["since"]],
            "Query.files": ["first": ["limit"], "after": ["cursor"]],
            "Query.diagnostics": ["first": ["limit"], "after": ["cursor"]],
        ])

    /// The names of the `id` of a file in the fields keyed by its id: `path`
    /// and each name of a path.
    private static let idAliases = [
        "path", "file", "filePath", "filename", "pathname", "dir", "directory", "folder", "dirpath", "fileId", "fileID",
    ]

    @Test("the table has each alias at each position, and no other alias")
    func theTableHasEachAlias() {
        let table = FileNames.file

        #expect(table.verbs == Self.expectedTable.verbs)
        #expect(table.parameters == Self.expectedTable.parameters)
        #expect(table.rootFields == Self.expectedTable.rootFields)
        #expect(table.arguments == Self.expectedTable.arguments)
        #expect(table.operationParameters == Self.expectedTable.operationParameters)
        #expect(table == Self.expectedTable)
    }

    /// The names that call each verb with and with no group, as the preamble
    /// of `tools` reads them.
    private static let expectedVerbs: [String: Set<String>] = [
        "files.read": [
            "show", "get", "cat", "view", "open", "readFile", "readText", "getFile", "showFile", "catFile", "viewFile",
            "openFile", "readTextFile",
        ],
        "files.write": ["save", "saveFile", "addFile", "createFile", "newFile", "writeFile"],
        "files.edit": ["updateFile", "editFile", "changeFile"],
        "files.list": ["ls", "dir", "listDir", "listDirectory", "readDir", "lsDir", "listFolder"],
        "files.glob": ["find", "findFiles", "listFiles", "globFiles", "matchFiles"],
        "files.grep": ["search", "rg", "findText", "searchText", "grepFiles", "searchFiles"],
        "files.patch": ["patchFiles"],
        "files.makeDirectory": ["mkdir", "makeDir", "createDirectory", "createDir", "newDirectory", "addFolder"],
        "files.delete": [
            "remove", "rm", "del", "unlink", "erase", "removeFile", "deleteFile", "rmFile", "delFile", "unlinkFile",
            "eraseFile",
        ],
        "files.removeDirectory": ["rmdir", "removeDir", "deleteDirectory", "deleteDir", "removeFolder"],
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
