// `SharedVerbAliasTests` — each verb alias that the sandbox took from its own
// word lists before the shared alias tables still calls the same verb.
//
// The old lists were the `words` of `FileNames.operations`, the rows of
// `shell.execute` and `snapshots.rollback` in `VerbSynonyms`, and the rows of
// `code_context`. The pairs are text here, as they were in those lists. Two
// changes are intended: `trash` no longer calls `files.delete`, and the
// endpoint names `catFile`, `unlinkFile` and `eraseFile` are new.

import Testing

@testable import FoundationModelsMultitool

/// Tests that the rows of ``VerbSynonyms`` from the alias tables keep each
/// old alias.
@Suite("SharedVerbAliasTests")
struct SharedVerbAliasTests {

    /// One old alias: the name, the path that it called, and whether the
    /// preamble bound it.
    struct OldAlias: Sendable, CustomTestStringConvertible {
        /// The name, as the old list wrote it.
        let name: String

        /// The path that the name called.
        let path: String

        /// Whether the preamble bound the name.
        let binds: Bool

        /// The name and the path, for the test report.
        var testDescription: String { "\(name) → \(path)" }
    }

    /// Makes the old aliases of one path.
    ///
    /// - Parameters:
    ///   - path: The path.
    ///   - names: The names that called the path.
    ///   - binds: Whether the preamble bound the names.
    /// - Returns: One alias for each name.
    private static func aliases(of path: String, _ names: [String], binds: Bool = true) -> [OldAlias] {
        names.map { name in OldAlias(name: name, path: path, binds: binds) }
    }

    /// The names that called a verb in each place, from the old lists.
    static let oldAliases =
        aliases(of: "files.read", ["show", "get", "cat", "view", "open", "readfile", "readtext", "getfile", "showfile"])
        + aliases(of: "files.write", ["save", "savefile", "addfile", "createfile", "writefile"])
        + aliases(of: "files.edit", ["updatefile", "editfile"])
        + aliases(of: "files.list", ["ls", "dir", "listdir", "listdirectory", "readdir", "lsdir", "listfolder"])
        + aliases(of: "files.glob", ["find", "findfiles", "listfiles", "globfiles", "matchfiles"])
        + aliases(of: "files.grep", ["search", "rg", "findtext", "searchtext", "grepfiles", "searchfiles"])
        + aliases(of: "files.patch", ["patchfiles"])
        + aliases(
            of: "files.makeDirectory", ["mkdir", "makedir", "createdirectory", "createdir", "newdirectory", "addfolder"])
        + aliases(of: "files.delete", ["remove", "rm", "del", "unlink", "erase", "removefile", "deletefile"])
        + aliases(of: "files.removeDirectory", ["rmdir", "removedir", "deletedirectory", "deletedir", "removefolder"])
        + aliases(of: "shell.execute", ["run", "exec", "runcommand", "command", "sh", "bash"])
        + aliases(of: "snapshots.rollback", ["reset", "rewind"], binds: false)
        + aliases(of: "code_context.searchSymbol", ["search", "find", "lookup", "symbol", "findsymbol", "searchsymbols"])
        + aliases(
            of: "code_context.getDefinition", ["definition", "goto", "gotodefinition", "finddefinition", "def"])
        + aliases(of: "code_context.getReferences", ["references", "refs", "usages", "findreferences", "findusages"])
        + aliases(of: "code_context.getInboundCalls", ["callers", "whocalls", "incomingcalls", "inboundcalls"])
        + aliases(of: "code_context.listSymbol", ["symbols", "outline", "listsymbols", "filesymbols"])
        + aliases(of: "code_context.grepCode", ["grep"])
        + aliases(of: "code_context.getCallgraph", ["callgraph"])
        + aliases(of: "code_context.getBlastradius", ["blastradius", "impact"])

    /// The names that called a verb only in its group, from the old lists.
    static let oldGroupAliases =
        aliases(of: "files.write", ["add", "create", "new"]) + aliases(of: "files.edit", ["update", "change"])
        + aliases(of: "files.list", ["all", "allfiles"])

    @Test("each old alias calls the same path, with the same binding", arguments: oldAliases)
    func eachOldAliasCallsItsPath(_ alias: OldAlias) {
        let rows = VerbSynonyms.rows(for: alias.name).filter { $0.path == alias.path }

        #expect(rows.map(\.binds) == [alias.binds])
    }

    @Test("each old alias of a group calls the same path in its group only", arguments: oldGroupAliases)
    func eachOldGroupAliasCallsItsPath(_ alias: OldAlias) {
        let row = VerbSynonyms.rows.first { $0.path == alias.path }

        #expect(row?.groupVerbs.contains { $0.lowercased() == alias.name } == true)
    }

    @Test("trash calls no verb: it becomes the verb that moves a file to the trash")
    func trashCallsNoVerb() {
        #expect(VerbSynonyms.rows(for: "trash").isEmpty)
    }

    @Test(
        "the files take the new names of the endpoint fields",
        arguments: [("catFile", "files.read"), ("unlinkFile", "files.delete"), ("eraseFile", "files.delete")])
    func theNewFieldNamesCallTheirVerb(name: String, path: String) {
        #expect(VerbSynonyms.rows(for: name).map(\.path) == [path])
    }
}
