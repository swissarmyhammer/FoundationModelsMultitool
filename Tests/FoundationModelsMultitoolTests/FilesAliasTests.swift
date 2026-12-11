// `FilesAliasTests` — the verbs of `tools.files` take the names of the table
// of the noun `file` (TestudoApp D250, D251). The `files` GraphQL endpoint is
// strict (Extras SHARED-SURFACES, "GraphQL is strict"): it refuses each such
// name with a correction that names the real name.
//
// Each case uses its own temporary session folder. The aliases are text here,
// because the verbs read one table.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A host tool that has an optional `path` and is not a verb of the files.
private struct PathEchoTool: Tool {
    /// The arguments of the tool.
    @Generable
    struct Arguments {
        /// The path, or `nil` for none.
        @Guide(description: "A path.")
        var path: String?
    }

    /// The name of the tool.
    let name = "echoPath"

    /// The description of the tool.
    let description = "Gives the path back."

    /// Gives the path back.
    ///
    /// - Parameter arguments: The path.
    /// - Returns: The path, or `none`.
    func call(arguments: Arguments) async throws -> String {
        arguments.path ?? "none"
    }
}

/// Behavioral tests for the shared aliases of the verbs of `tools.files` and
/// of ``FilesGraph``.
@Suite("FilesAliasTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesAliasTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// The text of each file that a case writes.
    private static let text = "hello\n"

    /// The aliases of `path`, the key of a file.
    static let pathAliases = [
        "id", "fileId", "fileID", "filePath", "file", "fileName", "dir", "directory", "folder", "dirPath", "pathName",
    ]

    /// The aliases of `find`, each with an alias of `replace`.
    static let editAliases = [
        ("oldText", "newText"), ("oldString", "newString"), ("old", "new"), ("search", "replacement"),
        ("from", "to"), ("before", "after"), ("original", "replace"),
    ]

    /// A session folder with the file `a.txt`.
    ///
    /// - Returns: The setup.
    private static func setupWithFile() throws -> Setup {
        let setup = Setup()
        try setup.write("a.txt", text: text)
        return setup
    }

    /// Runs a snippet with the files capability and one host tool.
    ///
    /// - Parameters:
    ///   - code: The snippet.
    ///   - setup: The session folder.
    /// - Returns: The answer of `runCode`.
    private static func run(_ code: String, in setup: Setup) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: setup.root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .addTool(PathEchoTool())
            .buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    // MARK: - The verbs

    /// The names that a model can write in `tools.files` for each verb.
    ///
    /// The long form of a verb that changes a file (`writeFile`, `editFile`)
    /// is no name of it (the coordinator, 2026-12-08: the long form is no
    /// alias). The old verbs `glob` and `grep` are names of `search`; the old
    /// verbs `delete` and `removeDirectory` are names of `trash`.
    private static let verbNames = [
        "read": [
            "show", "get", "cat", "view", "open", "readFile", "getFile", "showFile", "readText",
        ],
        "write": ["add", "create", "new", "save", "createFile", "addFile", "saveFile"],
        "edit": ["update", "change", "updateFile", "patch", "patchFiles"],
        "trash": [
            "delete", "remove", "rm", "del", "unlink", "erase", "deleteFile", "removeFile", "unlinkFile", "eraseFile",
            "removeDirectory", "rmdir", "removeDir", "deleteDirectory", "deleteDir", "removeFolder",
        ],
        "list": ["all", "allFiles", "ls", "dir", "listDir", "listDirectory", "readDir", "lsDir", "listFolder"],
        "search": [
            "find", "findFiles", "globFiles", "matchFiles", "rg", "findText", "searchText", "grepFiles",
        ],
    ]

    /// The names of `trash` say delete, so each one is the one function that
    /// runs `trash` with the fact `delete` (`DeleteAliasFactTests`), which
    /// `tools.files.delete` is.
    @Test("each other name of a verb is the verb", arguments: verbNames.keys.sorted())
    func eachNameIsItsVerb(_ verb: String) async throws {
        let names = try #require(Self.verbNames[verb])
        let function = verb == "trash" ? "delete" : verb
        let wrong = names.map { #"tools.files.\#($0) === tools.files.\#(function) ? "" : "\#($0)""# }

        let output = try await Self.run("return [\(wrong.joined(separator: ", "))].join(\"\");", in: Setup())

        #expect(output.contains(#""""#), "\(verb): \(output)")
    }

    @Test(
        "a verb of the catalog that each noun has does no work of a file with no group",
        arguments: ["all", "allFiles", "add", "create", "new", "update", "change"])
    func aCatalogVerbNeedsItsGroup(_ verb: String) async throws {
        let output = try await Self.run("return typeof tools.\(verb);", in: Setup())

        #expect(output.contains("undefined"), "output: \(output)")
    }

    @Test(
        "a made-up name that holds a name of the catalog is the verb that its other word means",
        arguments: [("findAllFiles", "search"), ("searchMatchFiles", "search"), ("searchShowFile", "search")])
    func aCatalogNameIsNotPartOfAnotherName(name: String, verb: String) async throws {
        let output = try await Self.run("return String(tools.files.\(name) === tools.files.\(verb));", in: Setup())

        #expect(output.contains("true"), "output: \(output)")
    }

    // MARK: - Two names in one call

    /// One call that gives two names of one parameter with different values,
    /// with the sentence of the conflict that names the parameter and the two
    /// names.
    static let twoNameCalls = [
        (#"read({ file: "a.txt", id: "7" })"#, "path two times, as file and id"),
        (#"read({ filename: "a.txt", fileId: "7", fileID: "8" })"#, "path 3 times, as fileID, fileId and filename"),
        (#"list({ dir: "sub", id: "7" })"#, "path two times, as dir and id"),
        (#"glob({ pattern: "*", folder: "sub", fileId: "7" })"#, "path two times, as fileId and folder"),
        (#"grep({ pattern: "hello", file: "a.txt", id: "sub" })"#, "path two times, as file and id"),
        (#"exists({ file: "a.txt", id: "7" })"#, "path two times, as file and id"),
        (#"exists({ file: "a.txt", filePath: "7" })"#, "path two times, as file and filePath"),
        (#"isFile({ filename: "a.txt", fileId: "7" })"#, "path two times, as fileId and filename"),
        (#"isDirectory({ dir: "sub", id: "7" })"#, "path two times, as dir and id"),
        (#"stat({ folder: "sub", fileID: "7" })"#, "path two times, as fileID and folder"),
    ]

    @Test("two names with different values give the conflict, which names the two", arguments: twoNameCalls)
    func twoNamesGiveTheConflict(call: String, conflict: String) async throws {
        let setup = try Self.setupWithFile()
        try setup.write("sub/inner.txt", text: "inner\n")

        let output = try await Self.run("return JSON.stringify(await tools.files.\(call));", in: setup)

        #expect(output.contains("The call gives the parameter \(conflict)"), "output: \(output)")
    }

    /// One write that gives two names of one parameter with different
    /// values, with the sentence of the conflict.
    static let twoNameWrites = [
        (#"write({ file: "a.txt", id: "7", content: "new\n" })"#, "path two times, as file and id"),
        (#"write({ path: "a.txt", content: "new\n", text: "other" })"#, "content two times, as content and text"),
        (#"edit({ file: "a.txt", id: "7", find: ["hello"], replace: ["bye"] })"#, "path two times, as file and id"),
        (#"edit({ path: "a.txt", find: "hello", oldText: "x", replace: "bye" })"#, "find two times, as find and oldText"),
        (
            #"edit({ path: "a.txt", edits: [{ oldText: "hello", old_string: "x", newText: "bye" }] })"#,
            "find two times, as oldText and old_string"
        ),
        (
            #"patch({ path: "a.txt", old_string: "hello", new_string: "bye", newText: "x" })"#,
            "replace two times, as newText and new_string"
        ),
    ]

    @Test("a write with two different values of one parameter changes nothing", arguments: twoNameWrites)
    func aConflictWritesNothing(call: String, conflict: String) async throws {
        let setup = try Self.setupWithFile()

        let output = try await Self.run("return await tools.files.\(call);", in: setup)

        #expect(output.contains("The call gives the parameter \(conflict)"), "output: \(output)")
        #expect(setup.text(of: "a.txt") == Self.text)
    }

    /// The edit of `tools.files` takes `content` too, and `text` is a name of
    /// `content`: an edit that gives `find` and `text` gives the two forms of
    /// an edit, and gets the correction that names them.
    @Test(
        "an edit with find and text answers the correction, and the file stays",
        arguments: [
            #"edit({ path: "a.txt", find: ["hello"], replace: ["bye"], text: "other" })"#,
            #"edit({ path: "a.txt", oldText: "hello", newText: "bye", text: "other" })"#,
        ])
    func anEditWithFindAndTextIsCorrected(call: String) async throws {
        let setup = try Self.setupWithFile()

        let output = try await Self.run("return await tools.files.\(call);", in: setup)

        #expect(output.contains("Give `content` to replace the whole file"), "output: \(output)")
        #expect(setup.text(of: "a.txt") == "hello\n", "output: \(output)")
    }

    /// One write that gives a parameter a value in one name only, or the same
    /// value in two names, with the text of `a.txt` after it.
    static let oneValueWrites = [
        (#"edit({ path: "a.txt", find: "", oldText: "hello", replace: "bye" })"#, "bye\n"),
        (#"edit({ path: "", file: "a.txt", edits: [{ find: " ", oldText: "hello", newText: "bye" }] })"#, "bye\n"),
        (#"patch({ path: "a.txt", find: null, old_string: "hello", new_string: "bye" })"#, "bye\n"),
        (#"write({ path: "a.txt", file: "a.txt", content: "new\n", text: null })"#, "new\n"),
        (#"write({ path: null, file: "a.txt", content: "" })"#, ""),
    ]

    @Test("a write with one value of each parameter runs", arguments: oneValueWrites)
    func oneValueRuns(call: String, text: String) async throws {
        let setup = try Self.setupWithFile()

        let output = try await Self.run("return await tools.files.\(call);", in: setup)

        #expect(setup.text(of: "a.txt") == text, "output: \(output)")
    }

    @Test(
        "the endpoint refuses an alias of a parameter, and changes nothing",
        arguments: [
            #"removeFile(input: { file: "a.txt", id: "7" })"#,
            #"updateFile(input: { id: "a.txt", content: "new", text: "other" })"#,
            #"updateFile(input: { id: "a.txt", find: ["hello"], oldText: ["x"], replace: ["bye"] })"#,
            #"updateFile(input: { id: "a.txt", find: ["hello"], replace: ["bye"], newText: ["x"] })"#,
        ])
    func theEndpointRefusesTwoNames(_ mutation: String) async throws {
        let setup = try Self.setupWithFile()

        let reply = try await setup.run("mutation { \(mutation) { id } }")

        #expect(!reply.messages.isEmpty)
        #expect(setup.text(of: "a.txt") == Self.text)
    }

    // MARK: - The parameters

    @Test("the verbs take each alias of the path", arguments: pathAliases)
    func eachPathAliasWorks(_ alias: String) async throws {
        let setup = try Self.setupWithFile()

        let read = try await Self.run(#"return await tools.files.read({ \#(alias): "a.txt" });"#, in: setup)

        #expect(read.contains("hello"), "read: \(read)")
    }

    /// The endpoint is strict: `removeFile` takes the name `path` only.
    @Test("removeFile refuses each alias of the path with a correction that names path", arguments: pathAliases)
    func removeFileRefusesEachPathAlias(_ alias: String) async throws {
        let setup = try Self.setupWithFile()

        let reply = try await setup.run(#"mutation { removeFile(input: { \#(alias): "a.txt" }) { path } }"#)

        #expect(reply.refusesWrongName(correctingTo: FileNames.key), "errors: \(reply.messages)")
    }

    @Test("name is not an alias of the path")
    func nameIsNotThePath() async throws {
        let setup = try Self.setupWithFile()

        let read = try await Self.run(#"return await tools.files.read({ name: "a.txt" });"#, in: setup)
        let query = try await setup.run(#"{ file(name: "a.txt") { path } }"#)

        #expect(read.contains(#"missing its required argument "path""#), "read: \(read)")
        #expect(query.data?["file"] as? [String: Any] == nil)
        #expect(!query.codes.isEmpty)
    }

    @Test(
        "the questions about a path take its alias id, and read past a name with no value",
        arguments: [#"{ id: "a.txt" }"#, #"{ dir: "", file: "a.txt" }"#, #"{ path: null, id: "a.txt" }"#])
    func existsTakesTheAliases(_ arguments: String) async throws {
        let output = try await Self.run(
            "return String(await tools.files.exists(\(arguments)));", in: try Self.setupWithFile())

        #expect(output.contains("true"), "output: \(output)")
    }

    @Test("id is an alias of the path only in the verbs of the files")
    func anotherToolDoesNotTakeTheID() async throws {
        let output = try await Self.run(#"return await tools.echoPath({ id: "a.txt" });"#, in: Setup())

        #expect(output.contains("none"), "output: \(output)")
    }

    @Test("the write verb takes text for the content")
    func textIsTheContent() async throws {
        let setup = Setup()

        _ = try await Self.run(#"return await tools.files.write({ path: "tool.txt", text: "one" });"#, in: setup)

        #expect(setup.text(of: "tool.txt") == "one")
    }

    /// The endpoint is strict: `addFile` takes the name `content` only.
    @Test("addFile refuses text with a correction that names content")
    func addFileRefusesText() async throws {
        let setup = Setup()

        let reply = try await setup.run(#"mutation { addFile(input: { id: "endpoint.txt", text: "two" }) { id } }"#)

        #expect(reply.refusesWrongName(correctingTo: FileNames.contentParameter), "errors: \(reply.messages)")
    }

    @Test("the edit verb takes content and its alias text", arguments: ["content", "text"])
    func theEditTakesTheContent(_ name: String) async throws {
        let tool = try Self.setupWithFile()

        _ = try await Self.run(#"return await tools.files.edit({ path: "a.txt", \#(name): "new" });"#, in: tool)

        #expect(tool.text(of: "a.txt") == "new")
    }

    @Test("updateFile takes content")
    func updateFileTakesTheContent() async throws {
        let endpoint = try Self.setupWithFile()

        _ = try await endpoint.run(#"mutation { updateFile(input: { id: "a.txt", content: "new" }) { id } }"#)

        #expect(endpoint.text(of: "a.txt") == "new")
    }

    @Test("an edit with its values by position is the same edit as before the content")
    func theEditTakesItsValuesByPosition() async throws {
        let setup = try Self.setupWithFile()

        _ = try await Self.run(#"return await tools.files.edit("a.txt", "hello", "bye");"#, in: setup)

        #expect(setup.text(of: "a.txt") == "bye\n")
    }

    @Test("the edit verb takes each alias of find and replace", arguments: editAliases)
    func eachEditAliasWorks(find: String, replace: String) async throws {
        let tool = try Self.setupWithFile()
        let fields = #"path: "a.txt", \#(find): ["hello"], \#(replace): ["bye"]"#

        _ = try await Self.run("return await tools.files.edit({ \(fields) });", in: tool)

        #expect(tool.text(of: "a.txt") == "bye\n")
    }

    /// The endpoint is strict: `updateFile` takes the names `find` and
    /// `replace` only.
    @Test("updateFile refuses an alias of find with a correction that names find")
    func updateFileRefusesAnAliasOfFind() async throws {
        let endpoint = try Self.setupWithFile()

        let reply = try await endpoint.run(
            #"mutation { updateFile(input: { id: "a.txt", oldText: ["hello"], replace: ["bye"] }) { id } }"#)

        #expect(reply.refusesWrongName(correctingTo: FileNames.findParameter), "errors: \(reply.messages)")
    }

    // MARK: - The queries

    /// Each other name of a query, with its real field and its document.
    static let queryNames = [
        ("listFiles", "files", "{ listFiles { items { path } } }"),
        ("allFiles", "files", "{ allFiles { items { path } } }"),
        ("tree", "files", "{ tree { items { path } } }"),
        ("fileTree", "files", "{ fileTree { items { path } } }"),
        ("getFile", "file", #"{ getFile(id: "a.txt") { path } }"#),
        ("showFile", "file", #"{ showFile(id: "a.txt") { path } }"#),
        ("readFile", "file", #"{ readFile(id: "a.txt") { path } }"#),
        ("catFile", "file", #"{ catFile(id: "a.txt") { path } }"#),
        ("viewFile", "file", #"{ viewFile(id: "a.txt") { path } }"#),
        ("openFile", "file", #"{ openFile(id: "a.txt") { path } }"#),
        ("changedFiles", "diffs", "{ changedFiles { path } }"),
    ]

    @Test(
        "the endpoint refuses each other name of a query with a correction that names the field",
        arguments: queryNames)
    func eachQueryNameIsRefused(name: String, field: String, document: String) async throws {
        let reply = try await Self.setupWithFile().run(document)

        #expect(reply.refusesWrongName(correctingTo: field), "\(name): \(reply.messages)")
    }

    @Test(
        "the subscription refuses its other names with a correction that names changes",
        arguments: ["fileChanges", "filesChanges"])
    func eachSubscriptionNameIsRefused(_ name: String) async throws {
        let setup = try Self.setupWithFile()
        let cursor = try await GraphQLReply.cursor(of: setup.graph)

        let responses = try await setup.graph.subscribe(
            query: "subscription($after: String) { \(name)(after: $after) { added } }",
            variables: ["after": .string(cursor)], operationName: nil, viewer: nil)
        let reply = try GraphQLReply(json: try #require(try await responses.first { _ in true }))

        #expect(reply.refusesWrongName(correctingTo: "changes"), "errors: \(reply.messages)")
    }

    // MARK: - The pages of glob

    /// The fixed modification date of each file of the page test, thus no
    /// test reads the clock: 2023-11-14 22:13:20 UTC.
    private static let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// The files of the page test: more than two pages of two.
    private static let pagedNames = ["a.txt", "b.txt", "c.txt", "d.txt", "e.txt"]

    @Test("tools.files.glob takes limit and cursor as themselves")
    func globDispatchPagesWithLimitAndCursor() async throws {
        let setup = Setup()
        for name in Self.pagedNames {
            try setup.write(name, text: Self.text)
            try FileManager.default.setAttributes(
                [.modificationDate: Self.fixedDate], ofItemAtPath: setup.root.appendingPathComponent(name).path)
        }
        let code = """
            const a = await tools.files.glob({ pattern: "*.txt", limit: 2 });
            const b = await tools.files.glob({ pattern: "*.txt", limit: 2, cursor: a.nextCursor });
            return JSON.stringify({ paths: a.files.concat(b.files).map(String) });
            """

        let output = try await Self.run(code, in: setup)
        let returned = try JSONDecoder().decode(String.self, from: Data(output.utf8))

        #expect(returned == #"{"paths":["e.txt","d.txt","c.txt","b.txt"]}"#, "output: \(output)")
    }

    /// The verb took `first` before; it takes `limit` in its place, with no
    /// alias. A snippet that still gives `first` gets the ordinary answer of a
    /// name that the verb does not know: the name has no effect, so the page
    /// has the default size and holds each of the five files.
    @Test("tools.files.glob has no name first: the old name gives the page of the default size")
    func globHasNoNameFirst() async throws {
        let setup = Setup()
        for name in Self.pagedNames {
            try setup.write(name, text: Self.text)
        }
        let code = """
            const a = await tools.files.glob({ pattern: "*.txt", first: 2 });
            return a.files.map(String);
            """

        let output = try await Self.run(code, in: setup)

        #expect(try RunOutput.decoded([String].self, from: output).count == Self.pagedNames.count, "output: \(output)")
    }

    /// The verb took `first` and `after` before; it took `limit` and `cursor`
    /// in their place, with no alias of `after`. A snippet that still gives
    /// `after` gets the ordinary answer of a name that the verb does not know:
    /// the name has no effect, so the call gives the first page again.
    @Test("tools.files.glob has no name after: the old name gives the first page again")
    func globHasNoNameAfter() async throws {
        let setup = Setup()
        for name in Self.pagedNames {
            try setup.write(name, text: Self.text)
            try FileManager.default.setAttributes(
                [.modificationDate: Self.fixedDate], ofItemAtPath: setup.root.appendingPathComponent(name).path)
        }
        let code = """
            const a = await tools.files.glob({ pattern: "*.txt", limit: 2 });
            const b = await tools.files.glob({ pattern: "*.txt", limit: 2, after: a.nextCursor });
            return JSON.stringify(b.files.map(String));
            """

        let output = try await Self.run(code, in: setup)
        let returned = try JSONDecoder().decode(String.self, from: Data(output.utf8))

        #expect(returned == #"["e.txt","d.txt"]"#, "output: \(output)")
    }
}
