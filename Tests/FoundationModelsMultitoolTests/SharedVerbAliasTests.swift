// `SharedVerbAliasTests` — each verb alias that the sandbox took from its own
// word lists before the shared alias tables still calls the same verb.
//
// The old lists were the `words` of `FileNames.operations`, the rows of
// `shell.execute` and `snapshots.rollback` in `VerbSynonyms`, and the rows of
// `code_context`. The pairs are text here, as they were in those lists, with
// the path of the verb of the noun tool that does the work now (step 5 of the
// unified namespace). The `code_context` group is now the `code` tool, whose
// own `search` is no other name of `searchSymbols`; its other verbs are
// fields of the GraphQL group `code`, with no alias. Two more changes are
// intended: `trash` is the verb of
// `tools.files` that moves a file to the Trash, and the
// endpoint takes 11 new names that the verb aliases of the table give:
// `catFile`, `viewFile`, `openFile` and `readTextFile` for `Query.file`;
// `newFile` and `saveFile` for `Mutation.addFile`; `changeFile` for
// `Mutation.updateFile`; and `rmFile`, `delFile`, `unlinkFile` and
// `eraseFile` for `Mutation.removeFile`.
//
// Each endpoint case uses its own temporary session folder.

import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests that the rows of ``VerbSynonyms`` from the alias tables keep each
/// old alias.
@Suite("SharedVerbAliasTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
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

    /// The names that called a verb in each place, from the old lists, each
    /// with the path of the verb of the noun tool that does its work now. A
    /// long form of a verb of the tool (`readfile`, `writefile`, `editfile`,
    /// `listfiles`, `searchfiles`) is no alias, the names of a new folder
    /// have no verb of `tools.files`, and the rollback of a snapshot is in
    /// the GraphQL group only.
    static let oldAliases =
        aliases(of: "files.read", ["show", "get", "cat", "view", "open", "readtext", "getfile", "showfile"])
        + aliases(of: "files.write", ["save", "savefile", "addfile", "createfile"])
        + aliases(of: "files.edit", ["updatefile", "patchfiles"])
        + aliases(of: "files.list", ["ls", "dir", "listdir", "listdirectory", "readdir", "lsdir", "listfolder"])
        + aliases(
            of: "files.search",
            ["find", "findfiles", "globfiles", "matchfiles", "rg", "findtext", "searchtext", "grepfiles"])
        + aliases(
            of: "files.trash",
            [
                "remove", "rm", "del", "unlink", "erase", "removefile", "deletefile", "rmdir", "removedir",
                "deletedirectory", "deletedir", "removefolder",
            ])
        + aliases(of: "shell.run", ["exec", "sh", "bash"])
        + aliases(of: "code.searchSymbols", ["find", "lookup", "symbol", "findsymbol", "searchsymbol"])

    /// The names that called a verb only in its group, from the old lists.
    static let oldGroupAliases =
        aliases(of: "files.write", ["add", "create", "new"]) + aliases(of: "files.edit", ["update", "change"])
        + aliases(of: "files.list", ["all", "allfiles"])

    @Test("each old alias calls the same path, with the same binding", arguments: oldAliases)
    func eachOldAliasCallsItsPath(_ alias: OldAlias) {
        let rows = VerbSynonyms.rows(for: alias.name).filter { $0.path == alias.path }

        #expect(rows.map(\.binds) == [alias.binds])
    }

    /// The old names that called a verb only as a whole name: the names of
    /// the endpoint field of a files verb that are not words of a model. A
    /// made-up name that holds such a name is not that verb.
    static let oldWholeAliases =
        aliases(of: "files.read", ["showfile"]) + aliases(of: "files.write", ["addfile", "createfile"])
        + aliases(of: "files.edit", ["updatefile", "patchfiles"])
        + aliases(of: "files.search", ["globfiles", "matchfiles", "grepfiles"])
        + aliases(of: "files.trash", ["removefile", "deletefile", "removefolder"])

    /// The old names of each path that the contained-verb table read: each
    /// name of the row that is not a whole name.
    ///
    /// - Parameter path: The path.
    /// - Returns: The names, lowercase.
    private static func containedNames(of path: String) -> Set<String> {
        let old = oldAliases.filter { $0.path == path }.map(\.name)
        let whole = oldWholeAliases.filter { $0.path == path }.map(\.name)
        return Set(old).subtracting(whole)
    }

    @Test("each old whole name stays a whole name", arguments: oldWholeAliases)
    func eachOldWholeNameStaysWhole(_ alias: OldAlias) {
        let row = VerbSynonyms.rows.first { $0.path == alias.path }

        #expect(row?.wholeVerbs.contains { $0.lowercased() == alias.name } == true)
    }

    @Test(
        "each old name that a made-up name can hold is still not a whole name",
        arguments: Set(oldAliases.map(\.path)).sorted())
    func eachOldContainedNameStaysContained(_ path: String) {
        let row = VerbSynonyms.rows.first { $0.path == path }
        let whole = Set(row?.wholeVerbs.map { $0.lowercased() } ?? [])

        #expect(whole.isDisjoint(with: Self.containedNames(of: path)))
    }

    @Test("each old alias of a group calls the same path in its group only", arguments: oldGroupAliases)
    func eachOldGroupAliasCallsItsPath(_ alias: OldAlias) {
        let row = VerbSynonyms.rows.first { $0.path == alias.path }

        #expect(row?.groupVerbs.contains { $0.lowercased() == alias.name } == true)
    }

    @Test("trash is no alias: it is the verb of the files tool that moves a file to the Trash")
    func trashCallsNoVerb() {
        #expect(VerbSynonyms.rows(for: "trash").isEmpty)
    }

    /// One new name of an endpoint field: the name, the field, the path of
    /// the verb that does the same work, and a document that calls the field
    /// by the name.
    struct NewFieldName: Sendable, CustomTestStringConvertible {
        /// The new name.
        let name: String

        /// The field that the name is an alias of.
        let field: String

        /// The path of the verb of `tools.files` that does the work.
        let path: String

        /// A document that calls the field by the name.
        let document: String

        /// The name and the field, for the test report.
        var testDescription: String { "\(name) → \(field)" }
    }

    /// Makes the new names of one field, each with its document.
    ///
    /// - Parameters:
    ///   - operation: The operation type of the field: `query` or
    ///     `mutation`.
    ///   - field: The field.
    ///   - path: The path of the verb that does the work.
    ///   - names: The new names.
    ///   - selection: The text after the name: the arguments and the
    ///     selection.
    /// - Returns: One case for each name.
    private static func newNames(
        _ operation: String, of field: String, path: String, _ names: [String], selection: String
    ) -> [NewFieldName] {
        names.map { name in
            NewFieldName(name: name, field: field, path: path, document: "\(operation) { \(name)\(selection) }")
        }
    }

    /// The 11 new names of the endpoint fields.
    static let newFieldNames =
        newNames(
            "query", of: "file", path: "files.read", ["catFile", "viewFile", "openFile", "readTextFile"],
            selection: #"(id: "a.txt") { path }"#)
        + newNames(
            "mutation", of: "addFile", path: "files.write", ["newFile", "saveFile"],
            selection: #"(input: { id: "b.txt", content: "x" }) { id }"#)
        + newNames(
            "mutation", of: "updateFile", path: "files.edit", ["changeFile"],
            selection: #"(input: { id: "a.txt", find: ["hello"], replace: ["bye"] }) { id }"#)
        + newNames(
            "mutation", of: "removeFile", path: "files.trash", ["rmFile", "delFile", "unlinkFile", "eraseFile"],
            selection: #"(input: { path: "a.txt" }) { id }"#)

    @Test("each new name of an endpoint field calls the verb of the field", arguments: newFieldNames)
    func eachNewFieldNameCallsItsVerb(_ new: NewFieldName) {
        #expect(VerbSynonyms.rows(for: new.name).map(\.path) == [new.path])
    }

    @Test(
        "the endpoint refuses each new name of a field with a correction that names the field",
        arguments: newFieldNames)
    func theEndpointRefusesEachNewName(_ new: NewFieldName) async throws {
        let setup = FilesGraphTests.Setup()
        try setup.write("a.txt", text: "hello\n")

        let reply = try await setup.run(new.document)

        #expect(reply.refusesWrongName(correctingTo: new.field), "\(new.name): \(reply.messages)")
    }

    @Test("a verb alias that is a name of the noun gives no field alias of the noun twice")
    func aNounVerbGivesNoNounNounAlias() {
        let aliases = ShellNames.command.fieldAliases(
            of: ShellNames.executeVerb, verb: ShellNames.executeVerb, nouns: [ShellNames.command.singular])

        #expect(!aliases.contains("commandCommand"))
    }
}
