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
///
/// The names that a model uses for a parameter of any tool, for example `file`
/// for `path`, are in ``ToolInvoker/argumentSynonyms``. The table reads them
/// from there.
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

    /// The parameter of the pattern of a search.
    private static let patternParameter = "pattern"

    /// The parameter of the text that an edit finds.
    static let findParameter = "find"

    /// The parameter of the full content of a file.
    static let contentParameter = "content"

    /// The parameter of the text that an edit writes.
    static let replaceParameter = "replace"

    /// The verbs of the tags of a catalog item, which a file does not have.
    private static let tagVerbs = ["tag", "untag"]

    /// The parameter of the tags of a catalog item, which a file does not
    /// have.
    private static let tagsParameter = "tags"

    /// The table of the noun `file`: the standard table of a catalog noun
    /// whose key is `path`, and the names that are special to a file.
    ///
    /// A file has no layer, no diagnostics, no search of the contract and no
    /// tags, so the table has no name for them.
    static let file: NounAliasTable = {
        var catalog = NounAliasTable.makeCatalog(singular: "file", plural: "files", key: key)
        catalog.parameters["layer"] = nil
        catalog.rootFields["Query"]?["diagnostics"] = nil
        // The standard table has the search of a catalog noun from Extras
        // d89c69a. The files do not have it: `searchFiles` is an alias of `grep`.
        catalog.operationParameters["search"] = nil
        catalog.rootFields["Query"]?["searchFiles"] = nil
        catalog.arguments["Query.searchFiles"] = nil
        // The standard table has the tags of a catalog item from Extras
        // 4b2f916. A file has no tags.
        for verb in tagVerbs {
            catalog.verbs[verb] = nil
        }
        catalog.parameters[tagsParameter] = nil
        let verbs = verbAliases.merging(groupVerbAliases, uniquingKeysWith: +).compactMap { verb, names in
            let aliases = names.filter { !NameMatcher.hasSameWords($0, as: verb) }
            return aliases.isEmpty ? nil : (verb, aliases)
        }
        var table = catalog.adding(
            verbs: Dictionary(uniqueKeysWithValues: verbs),
            parameters: [
                key: generalAliases(of: key, without: catalog.parameters[key] ?? []),
                patternParameter: generalAliases(of: patternParameter, without: []),
                findParameter: ["oldText", "oldString", "old", "search", "from", "before", "original"],
                replaceParameter: ["newText", "newString", "new", "to", "after", "replacement"],
            ],
            rootFields: [
                "Query": [
                    "files": ["tree", "fileTree"], "diffs": ["changedFiles"], "diff": [],
                    "glob": ["globFiles", "matchFiles"], "grep": ["grepFiles", "searchFiles"],
                ],
                "Mutation": [
                    "patchFiles": ["patch"], "addFolder": ["makeDirectory"], "removeFolder": ["removeDirectory"],
                ],
            ])
        for operation in operations {
            guard let (root, name) = operation.field, catalog.rootFields[root]?[name] != nil else {
                continue
            }
            let aliases = table.fieldAliases(of: name, verb: operation.verb, nouns: [table.singular])
            table.rootFields[root]?[name] = aliases + (bareFieldAliases[name] ?? [])
        }
        return table
    }()

    /// The aliases of a parameter that each tool takes.
    ///
    /// - Parameters:
    ///   - parameter: The parameter.
    ///   - aliases: The aliases that the parameter has already.
    /// - Returns: The other aliases: the names of a file, then the other names,
    ///   each in alphabetical order. A reader that takes the first name of a
    ///   call thus takes `file` before `dir`.
    private static func generalAliases(of parameter: String, without aliases: [String]) -> [String] {
        let names = (ToolInvoker.argumentSynonyms[parameter] ?? []).sorted().filter { name in
            !aliases.contains { alias in VerbSynonyms.normalized(alias) == name }
        }
        return names.filter { $0.hasPrefix("file") } + names.filter { !$0.hasPrefix("file") }
    }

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

    /// The aliases of the parameters, in the form that ``ToolInvoker``
    /// compares: lowercase, with no `_` or `-`.
    static let argumentAliases = file.parameters.mapValues { aliases in Set(aliases.map(VerbSynonyms.normalized)) }
}

// MARK: - The verbs

/// A verb of `tools.files`: its parameters take the aliases of ``FileNames``.
protocol FileVerb: ArgumentAliasing {}

extension FileVerb {
    /// The aliases of the parameters of the noun `file`.
    var argumentAliases: [String: Set<String>] {
        FileNames.argumentAliases
    }
}

extension Read: FileVerb {}
extension Write: FileVerb {}
extension MakeDirectory: FileVerb {}
extension RemoveDirectory: FileVerb {}
extension Delete: FileVerb {}
extension Edit: FileVerb {
    /// The aliases for a call. A call with `find` edits a part of the file, so
    /// `text` is not the full content of the file there, and it stops no edit
    /// (D86).
    ///
    /// - Parameter names: The arguments that the call gives.
    /// - Returns: The aliases of each argument.
    func argumentAliases(besides names: Set<String>) -> [String: Set<String>] {
        guard names.contains(FileNames.findParameter) else {
            return argumentAliases
        }
        return argumentAliases.filter { parameter, _ in parameter != FileNames.contentParameter }
    }
}
extension Patch: FileVerb {}
extension List: FileVerb {}
extension Glob: FileVerb {}
extension Grep: FileVerb {}
