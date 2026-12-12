// `FileNames` — the one alias table of the noun `file`: the verbs of
// `tools.files` read it (TestudoApp D250, D251). The `files` GraphQL endpoint
// reads no alias: GraphQL is strict (Extras SHARED-SURFACES, "GraphQL is
// strict").

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The names and the aliases of the noun `file`.
///
/// The package writes each alias one time. These read the table:
///
/// - ``VerbSynonyms`` takes the other names of each verb of `tools.files`: the
///   aliases of its operation, and the names of the field that does the same
///   work (``fieldVerbNames(of:)``).
/// - ``ToolInvoker`` takes the aliases of the parameters of each ``FileVerb``.
enum FileNames {
    // MARK: - The operations

    /// One verb of the table, with the verb of `tools.files` and the endpoint
    /// field that do the same work.
    struct Operation: Sendable {
        /// The verb of the catalog operation, or the verb of the work when the
        /// catalog has no such operation: the key of the verb in the table.
        let verb: String

        /// The name of the verb in `tools.files` that does the work: the model
        /// name of an operation of the `files` noun tool (``FilesTool``).
        let toolVerb: String

        /// The root type and the name of the endpoint field that does the same
        /// work, or `nil` for none.
        let field: (root: String, name: String)?
    }

    /// Each verb of the table that a verb of `tools.files` does, with that
    /// verb (``toolOperationVerbs``).
    ///
    /// `list` has no field: it gives the entries of one folder, and
    /// `Query.files` gives the tree below the folder. `search` has no field
    /// either: it is the verb of the tool, and its fields are `glob` and
    /// `grep`. `makeDirectory` has no row: no operation of the tool does its
    /// work alone, and its field `addFolder` is in the `files` GraphQL group.
    static let operations = [
        Operation(verb: "show", toolVerb: "read", field: ("Query", "file")),
        Operation(verb: "add", toolVerb: "write", field: ("Mutation", "addFile")),
        Operation(verb: "edit", toolVerb: "edit", field: ("Mutation", "updateFile")),
        Operation(verb: "list", toolVerb: "list", field: nil),
        Operation(verb: "glob", toolVerb: "search", field: ("Query", "glob")),
        Operation(verb: "grep", toolVerb: "search", field: ("Query", "grep")),
        Operation(verb: SearchNames.verb, toolVerb: "search", field: nil),
        Operation(verb: "patch", toolVerb: "edit", field: ("Mutation", "patchFiles")),
        Operation(verb: "remove", toolVerb: "trash", field: ("Mutation", "removeFile")),
        Operation(verb: "removeDirectory", toolVerb: "trash", field: ("Mutation", "removeFolder")),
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
    /// `find` for the name search of `files.search`. Run
    /// bench24-1023b called `files.search` for the text search of
    /// `files.search` and a bare `ls` for `files.list`. The other names are
    /// the same intent in the words of a shell.
    ///
    /// In the tool, `listFiles` and `findFiles` are `glob`. `find` is the
    /// alias of `search` (``SearchNames``): the search of the files, by name
    /// or by text, and never a list. `glob` keeps its own name. The endpoint
    /// takes `search` only: GraphQL is strict. `trash` is not an alias of
    /// `remove`: it becomes the verb that moves a file to the trash.
    static let verbAliases: [String: [String]] = [
        "show": ["show", "get", "read", "cat", "view", "open", "readFile", "readText", "getFile"],
        "add": ["write", "save", "saveFile"],
        "list": ["ls", "dir", "listDir", "listDirectory", "readDir", "lsDir", "listFolder"],
        SearchNames.verb: [SearchNames.findVerb],
        "glob": ["findFiles", "listFiles"],
        "grep": ["search", "rg", "findText", "searchText", "searchFiles"],
        "makeDirectory": ["mkdir", "makeDir", "createDirectory", "createDir", "newDirectory"],
        "remove": ["remove", "delete", "rm", "del", "unlink", "erase"],
        "removeDirectory": ["rmdir", "removeDir", "deleteDirectory", "deleteDir"],
    ]

    /// The verb aliases that the noun `file` adds and that call the verb
    /// only in the group `files`. In the tool, `allFiles` is `list`, as `all`
    /// is.
    static let groupVerbAliases: [String: [String]] = ["list": ["allFiles"]]

    /// The other names of the tool verbs whose endpoint field has no verb in
    /// its name: each such name is the bare verb of the tool.
    private static let bareFieldVerbNames = ["addFile": ["write"], "updateFile": ["edit"], "removeFile": ["delete"]]

    /// The other names of the tool verbs whose endpoint field is not a field
    /// of the catalog contract, by the name of the field: for example
    /// `matchFiles` for the field `glob`, the name search of `files.search`.
    /// A document of the endpoint takes none of them: GraphQL is strict. The
    /// name hints of the group give each one as a "Did you mean" of its
    /// field (``GroupNameHints``).
    static let namedFieldVerbNames = [
        "glob": ["globFiles", "matchFiles"], "grep": ["grepFiles"], "patchFiles": ["patch"],
        "addFolder": ["makeDirectory"], "removeFolder": ["removeDirectory"],
    ]

    // MARK: - The table

    /// The parameter that is the key of a file.
    static let key = "path"

    /// The root field of the search of the files: the standard name of the
    /// group (`GraphQLCatalogGroup.Standard.search`).
    static let searchField = GraphQLCatalogGroup.Standard.search

    /// The root field of the search of the files in the catalog contract:
    /// `search<Nouns>`, the long form that the group maps to ``searchField``.
    static let contractSearchField = "searchFiles"

    /// The names of the search of the files that no tool verb of another
    /// field takes: ``searchField`` and ``contractSearchField``.
    static let searchNames = [searchField, contractSearchField]

    /// The parameter of the pattern of a search.
    private static let patternParameter = "pattern"

    /// The parameter of the text that an edit finds.
    static let findParameter = "find"

    /// The parameter of the full content of a file.
    static let contentParameter = "content"

    /// The parameter of the text that an edit writes.
    static let replaceParameter = "replace"

    /// The names of a path that each tool took before the alias tables. The
    /// file table, the git table and the export of a session read this list. A
    /// call that gives two of them with different values gets the conflict.
    /// The evidence: SWE-bench run bench24-1023, where the model called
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
    /// A file has no layer, and its search takes no parameter alias of the
    /// contract, so the table has no name for them. The table keeps the
    /// names of the tags of the contract (Extras 4b2f916): the catalog check
    /// asks for them.
    static let file: NounAliasTable = {
        var catalog = NounAliasTable.makeCatalog(singular: "file", plural: "files", key: key)
        catalog.parameters["layer"] = nil
        // The standard table has the search of a catalog noun from Extras
        // d89c69a. The search of the files takes no parameter alias of that
        // table: the names of a text search are the names of `grep`.
        catalog.operationParameters["search"] = nil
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
            ])
        let catalogKeyAliases = (catalog.parameters[key] ?? []).filter { alias in
            !pathAliases.contains { NameMatcher.hasSameWords($0, as: alias) }
        }
        table.parameters[key] = pathAliases + catalogKeyAliases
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
    ///
    /// The long form of a verb of the tool, its verb and its noun, for
    /// example `tools.files.listFiles` for `tools.files.list`, is another
    /// spelling of the name of the verb and no alias (the coordinator,
    /// 2026-12-08), as for `tools.sessions`. It gets the ordinary
    /// unknown-name answer, so no row has it.
    ///
    /// Two verbs of the table can have one verb of the tool (`glob` and `grep`
    /// are `search`), so the names of the operations of one path join into
    /// one row: each path has one row.
    static let verbSynonyms: [VerbSynonym] = {
        var rows: [VerbSynonym] = []
        for operation in operations {
            let row = synonymRow(of: operation)
            guard let index = rows.firstIndex(where: { $0.path == row.path }) else {
                rows.append(row)
                continue
            }
            rows[index] = VerbSynonym(
                path: row.path, verbs: rows[index].verbs.union(row.verbs), binds: true,
                groupVerbs: rows[index].groupVerbs.union(row.groupVerbs),
                wholeVerbs: rows[index].wholeVerbs.union(row.wholeVerbs))
        }
        return rows
    }()

    /// The row of ``VerbSynonyms`` of one verb of the table: the words of a
    /// model and the names of its endpoint field call the verb of the tool in
    /// each place, and the other names of the verb in the table call it only
    /// in the group.
    ///
    /// - Parameter operation: The verb of the table.
    /// - Returns: The row.
    private static func synonymRow(of operation: Operation) -> VerbSynonym {
        let words = verbAliases[operation.verb] ?? []
        let fields = fieldNames(of: operation)
        let tableNames = [operation.verb] + (file.verbs[operation.verb] ?? [])
        let excluded = [operation.toolVerb] + toolLongForms
        return VerbSynonym(
            path: "files.\(operation.toolVerb)",
            verbs: VerbSynonyms.names(words + fields, without: excluded), binds: true,
            groupVerbs: VerbSynonyms.names(tableNames, without: words + fields + excluded),
            wholeVerbs: VerbSynonyms.names(fields, without: words + excluded))
    }

    /// The long form of each operation of the `files` noun tool: its verb and
    /// its noun in camel case, for example `listFiles`.
    private static let toolLongForms = FilesTool.operations.map { operation in
        OperationVerbTool.verbName(for: "\(operation.verb) \(operation.noun)")
    }

    /// The names of the endpoint field of an operation. A query of the catalog
    /// has the name of the noun, which is not the name of some work.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The name of the field and its other names as a tool verb
    ///   (``fieldVerbNames(of:)``), or none for an operation with no field.
    private static func fieldNames(of operation: Operation) -> [String] {
        guard let (_, name) = operation.field else {
            return []
        }
        return (name == file.singular ? [] : [name]) + fieldVerbNames(of: operation)
    }

    /// The other names of a tool verb that come from the name of its endpoint
    /// field: each name of the verb with the noun, for example `catFile` for
    /// `files.read`, the bare verb of a field with no verb in its name, and
    /// the names of a field that is not a field of the catalog contract
    /// (``namedFieldVerbNames``). These names are for `tools.files` only: a
    /// document of the endpoint takes the name of the field alone.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The names, or none for an operation with no field.
    private static func fieldVerbNames(of operation: Operation) -> [String] {
        guard let (_, name) = operation.field else {
            return []
        }
        if let names = namedFieldVerbNames[name] {
            return names
        }
        let verbNames = file.fieldAliases(of: name, verb: operation.verb, nouns: [file.singular])
            .filter { alias in !searchNames.contains { NameMatcher.hasSameWords(alias, as: $0) } }
        return verbNames + (bareFieldVerbNames[name] ?? [])
    }
}

// MARK: - The verbs

/// An engine of the `files` noun tool. No registry of the package mounts it;
/// a caller that mounts it as a tool (a test) gets the aliases of the table
/// of the noun `file` (``FileNames/file``) for its parameters.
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
extension Write: FileVerb {
    /// An empty content writes an empty file.
    var parametersThatAcceptEmptyText: Set<String> {
        [FileNames.contentParameter]
    }
}
extension MakeDirectory: FileVerb {}
extension RemoveDirectory: FileVerb {}
extension Delete: FileVerb {}
extension Edit: FileVerb {
    /// An empty content makes the file empty, and an empty replace text
    /// removes the found text.
    var parametersThatAcceptEmptyText: Set<String> {
        [FileNames.contentParameter, FileNames.replaceParameter]
    }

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
