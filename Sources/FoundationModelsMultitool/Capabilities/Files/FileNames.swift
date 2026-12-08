// `FileNames` — the one alias table of the noun `file`: the verbs of
// `tools.files` and the `files` GraphQL endpoint read it (TestudoApp D250,
// D251).

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The names and the aliases of the noun `file`.
///
/// The package writes each alias one time. These read the table:
///
/// - ``FilesGraph`` takes the root fields, the arguments and the parameters.
/// - ``VerbSynonyms`` takes the other names of each verb of `tools.files`: the
///   aliases of its operation, and the names of the field that does the same
///   work.
/// - ``ToolInvoker`` takes the aliases of the parameters of each ``FileVerb``.
enum FileNames {
    // MARK: - The operations

    /// One verb of `tools.files`, with the operation and the endpoint field
    /// that do the same work.
    struct Operation: Sendable {
        /// The verb of the catalog operation, or the verb of `tools.files` when
        /// the catalog has no such operation: the key of the verb in the table.
        let verb: String

        /// The name of the verb in `tools.files`.
        let toolVerb: String

        /// The root type and the name of the endpoint field that does the same
        /// work, or `nil` for none.
        let field: (root: String, name: String)?
    }

    /// Each verb of `tools.files`.
    ///
    /// `list` has no field: it gives the entries of one folder, and
    /// `Query.files` gives the tree below the folder.
    static let operations = [
        Operation(verb: "show", toolVerb: "read", field: ("Query", "file")),
        Operation(verb: "add", toolVerb: "write", field: ("Mutation", "addFile")),
        Operation(verb: "edit", toolVerb: "edit", field: ("Mutation", "updateFile")),
        Operation(verb: "list", toolVerb: "list", field: nil),
        Operation(verb: "glob", toolVerb: "glob", field: ("Query", "glob")),
        Operation(verb: "grep", toolVerb: "grep", field: ("Query", "grep")),
        Operation(verb: "patch", toolVerb: "patch", field: ("Mutation", "patchFiles")),
        Operation(verb: "makeDirectory", toolVerb: "makeDirectory", field: ("Mutation", "addFolder")),
        Operation(verb: "remove", toolVerb: "delete", field: ("Mutation", "removeFile")),
        Operation(verb: "removeDirectory", toolVerb: "removeDirectory", field: ("Mutation", "removeFolder")),
    ]

    /// The verb aliases that the noun `file` adds to the catalog contract:
    /// the words of a model for the work of each verb.
    ///
    /// Each name here calls its verb in `tools.files` and with no group. The
    /// other names of a verb in the table, the names of the catalog contract
    /// and ``groupVerbAliases``, call the verb only in the group. A list that
    /// holds its own verb, or a name of the catalog contract, makes that name
    /// a word of a model too: `show` and `get` call `files.read` with no
    /// group.
    ///
    /// The evidence: the SWE-bench run of 2026-10-05 called `listFiles` and
    /// `find` for `files.glob`. Run bench24-1023b called `files.search` for
    /// `files.grep` and a bare `ls` for `files.list`. The other names are the
    /// same intent in the words of a shell.
    ///
    /// In the tool, `listFiles` and `findFiles` are `glob`. `find` names a
    /// search and never a list (catalog contract), so the endpoint has no
    /// `findFiles`; it becomes the search of the files with card
    /// 01M98A8VK8FJCHQJPRNJDXGEKT. `trash` is not an alias of `remove`: it
    /// becomes the verb that moves a file to the trash.
    static let verbAliases: [String: [String]] = [
        "show": ["show", "get", "read", "cat", "view", "open", "readFile", "readText", "getFile"],
        "add": ["write", "save", "saveFile"],
        "list": ["ls", "dir", "listDir", "listDirectory", "readDir", "lsDir", "listFolder"],
        "glob": ["find", "findFiles", "listFiles"],
        "grep": ["search", "rg", "findText", "searchText", "searchFiles"],
        "makeDirectory": ["mkdir", "makeDir", "createDirectory", "createDir", "newDirectory"],
        "remove": ["remove", "delete", "rm", "del", "unlink", "erase"],
        "removeDirectory": ["rmdir", "removeDir", "deleteDirectory", "deleteDir"],
    ]

    /// The verb aliases that the noun `file` adds and that call the verb
    /// only in the group `files`. In the tool, `allFiles` is `list`, as `all`
    /// is. In the endpoint, `allFiles` is `files`.
    static let groupVerbAliases: [String: [String]] = ["list": ["allFiles"]]

    /// The aliases of the endpoint fields with no verb in them: each such
    /// alias is the bare verb of the tool.
    private static let bareFieldAliases = ["addFile": ["write"], "updateFile": ["edit"], "removeFile": ["delete"]]

    // MARK: - The table

    /// The parameter that is the key of a file.
    static let key = "path"

    /// The root field of the search of the files. No other field takes its
    /// name as an alias.
    static let searchField = "searchFiles"

    /// The fields of the endpoint whose argument or `input` field `id` is the
    /// path of a file, by their coordinate.
    static let idKeyedFields = ["Query.file", "Mutation.addFile", "Mutation.updateFile", "Mutation.trashFile"]

    /// The parameter of the pattern of a search.
    private static let patternParameter = "pattern"

    /// The parameter of the text that an edit finds.
    static let findParameter = "find"

    /// The parameter of the full content of a file.
    static let contentParameter = "content"

    /// The parameter of the text that an edit writes.
    static let replaceParameter = "replace"

    /// The names of a path that each tool took before the alias tables, in
    /// the one order that each reader tries them: a call that gives two names
    /// of a path uses the first one. The file table, the git table, the
    /// export of a session and the questions about a path of the preamble
    /// (`files.exists` and the others) read this list. These names come before
    /// the names of the catalog contract (`id`, `fileId`, `fileID`), so
    /// `{ file: "a.txt", id: "7" }` is the file `a.txt` (D86). The evidence:
    /// SWE-bench run bench24-1023, where the model called
    /// `tools.files.read({ file: "…" })` and got "missing its required
    /// argument \"path\"".
    static let pathAliases = fileNameAliases + folderNameAliases

    /// The names of ``pathAliases`` that name a file. The file that an export
    /// of a session writes takes only these.
    static let fileNameAliases = ["file", "filePath", "filename", "pathname"]

    /// The names of ``pathAliases`` that name a folder. A folder is no file
    /// that a verb writes.
    static let folderNameAliases = ["dir", "directory", "folder", "dirpath"]

    /// The names of the pattern of a search that each tool took before the
    /// alias tables.
    static let patternAliases = ["expression", "query", "regex", "regexp", "search"]

    /// The table of the noun `file`: the standard table of a catalog noun
    /// whose key is `path`, and the names that are special to a file.
    ///
    /// A file has no layer, no diagnostics and no search of the contract, so
    /// the table has no name for them. The table keeps the names of the tags
    /// of the contract (Extras 4b2f916): the catalog check asks for them.
    static let file: NounAliasTable = {
        var catalog = NounAliasTable.makeCatalog(singular: "file", plural: "files", key: key)
        catalog.parameters["layer"] = nil
        catalog.rootFields["Query"]?["diagnostics"] = nil
        // The standard table has the search of a catalog noun from Extras
        // d89c69a. The root field `searchFiles` is the search of the files, and
        // it takes no alias of the table: the names of a text search are the
        // names of `grep`.
        catalog.operationParameters["search"] = nil
        catalog.rootFields["Query"]?["searchFiles"] = nil
        catalog.arguments["Query.searchFiles"] = nil
        let verbs = verbAliases.merging(groupVerbAliases, uniquingKeysWith: +).compactMap { verb, names in
            let aliases = names.filter { !NameMatcher.hasSameWords($0, as: verb) }
            return aliases.isEmpty ? nil : (verb, aliases)
        }
        var table = catalog.adding(
            verbs: Dictionary(uniqueKeysWithValues: verbs),
            parameters: [
                patternParameter: patternAliases,
                findParameter: ["oldText", "oldString", "old", "search", "from", "before", "original"],
                replaceParameter: ["newText", "newString", "new", "to", "after", "replacement"],
            ],
            rootFields: [
                "Query": [
                    "files": ["tree", "fileTree"], "diffs": ["changedFiles"], "diff": [],
                    "glob": ["globFiles", "matchFiles"], "grep": ["grepFiles"],
                ],
                "Mutation": [
                    "patchFiles": ["patch"], "addFolder": ["makeDirectory"], "removeFolder": ["removeDirectory"],
                ],
            ])
        let catalogKeyAliases = (catalog.parameters[key] ?? []).filter { alias in
            !pathAliases.contains { NameMatcher.hasSameWords($0, as: alias) }
        }
        table.parameters[key] = pathAliases + catalogKeyAliases
        // The fields keyed by the id of a file take `path` and each name of a
        // path for their `id`, so a call that names the path still reaches it.
        let idAliases = [key] + table.parameters[key, default: []].filter { alias in
            !NameMatcher.hasSameWords(alias, as: NounAliasTable.idParameter)
        }
        for coordinate in idKeyedFields {
            table.arguments[coordinate, default: [:]][NounAliasTable.idParameter] = idAliases
        }
        for operation in operations {
            guard let (root, name) = operation.field, catalog.rootFields[root]?[name] != nil else {
                continue
            }
            let aliases = table.fieldAliases(of: name, verb: operation.verb, nouns: [table.singular])
                .filter { alias in !NameMatcher.hasSameWords(alias, as: searchField) }
            table.rootFields[root]?[name] = aliases + (bareFieldAliases[name] ?? [])
        }
        return table
    }()

    // MARK: - The operations of the noun tool

    /// The verb of the operation of the `files` noun tool (``FilesTool``)
    /// that does the work of each verb of the table. `makeDirectory` has
    /// none: `write file` makes each folder of its path.
    static let toolOperationVerbs = [
        "show": "read", "add": "write", "edit": "edit", "list": "list", "search": "search", "glob": "search",
        "grep": "search", "patch": "edit", "remove": "trash", "removeDirectory": "trash",
    ]

    /// The verb aliases of the `files` noun tool: each verb of
    /// ``toolOperationVerbs`` that is not the verb of an operation, and each
    /// alias of that verb in the table, to the verb of the operation that
    /// does its work. Thus `cat file` runs `read file`, `rm file` runs
    /// `trash file`, and `find files` runs `search files`. When an alias
    /// names two operations, the lesser verb wins, as in the resolver.
    static let toolOperationVerbAliases: [String: String] = {
        let pairs = toolOperationVerbs.flatMap { verb, operationVerb in
            ([verb] + (file.verbs[verb] ?? [])).filter { $0 != operationVerb }.map { ($0, operationVerb) }
        }
        return Dictionary(pairs, uniquingKeysWith: min)
    }()

    // MARK: - The readers

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.files`, from the
    /// table: the words of a model (``verbAliases``) and the names of the
    /// endpoint field call the verb in each place, and the other names of the
    /// verb in the table call it only in the group.
    static let verbSynonyms: [VerbSynonym] = operations.map { operation in
        let words = verbAliases[operation.verb] ?? []
        let fields = fieldNames(of: operation)
        let tableNames = [operation.verb] + (file.verbs[operation.verb] ?? [])
        return VerbSynonym(
            path: "files.\(operation.toolVerb)",
            verbs: VerbSynonyms.names(words + fields, without: [operation.toolVerb]), binds: true,
            groupVerbs: VerbSynonyms.names(tableNames, without: words + fields + [operation.toolVerb]),
            wholeVerbs: VerbSynonyms.names(fields, without: words + [operation.toolVerb]))
    }

    /// The names of the endpoint field of an operation. A query of the catalog
    /// has the name of the noun, which is not the name of some work.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The names, or none for an operation with no field.
    private static func fieldNames(of operation: Operation) -> [String] {
        guard let (root, name) = operation.field else {
            return []
        }
        return (name == file.singular ? [] : [name]) + (file.rootFields[root]?[name] ?? [])
    }
}

// MARK: - The verbs

/// A verb of `tools.files`: its parameters take the aliases of the table of
/// the noun `file` (``FileNames/file``).
protocol FileVerb: NounAliasedTool {}

extension FileVerb {
    /// The table of the noun `file`.
    var aliasTable: NounAliasTable {
        FileNames.file
    }

    /// The verb of the operation of the table that does the work of this
    /// verb, for example `show` for `read`.
    var aliasVerb: String {
        FileNames.operations.first { $0.toolVerb == name }?.verb ?? name
    }
}

extension Read: FileVerb {}
extension Write: FileVerb {}
extension MakeDirectory: FileVerb {}
extension RemoveDirectory: FileVerb {}
extension Delete: FileVerb {}
extension Edit: FileVerb {
    /// The parameters whose aliases a call does not take. A call with `find`
    /// edits a part of the file, so `text` is not the full content of the
    /// file there, and it stops no edit (D86).
    ///
    /// - Parameter names: The arguments that the call gives.
    /// - Returns: `content` for a call with `find`, else none.
    func parametersWithNoAlias(besides names: Set<String>) -> Set<String> {
        names.contains(FileNames.findParameter) ? [FileNames.contentParameter] : []
    }
}
extension Patch: FileVerb {}
extension List: FileVerb {}
extension Glob: FileVerb {}
extension Grep: FileVerb {}
