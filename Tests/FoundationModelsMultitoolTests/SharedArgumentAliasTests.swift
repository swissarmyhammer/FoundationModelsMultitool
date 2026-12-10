// `SharedArgumentAliasTests` — each argument alias that the sandbox took from
// its own lists before the shared alias tables still renames to the same
// parameter of each verb of this package.
//
// The old lists were `ToolInvoker.argumentSynonyms` (each tool took them),
// the aliases of the noun `file` (`FileNames.argumentAliases`) and the
// aliases of `git.blame`. They are text here, as they were in those lists.
// The verbs are the verbs of code mode of `tools.files`, `tools.shell`,
// `tools.sessions` and `tools.mcpServers` (one `OperationVerbTool` for each
// operation), which took the general names. Git is a group of the `graphql`
// tool only, thus it has no verb here.
//
// Three changes are intended. A tool with no alias table, for example a tool
// of the host, takes no alias now: only its own names in another case or
// separator. A name that is an alias of two parameters that a call does not
// give stops the call with a corrective that names the two parameters. And
// a name of a folder (`folder`, `dir`, `directory`, `dirpath`) is no longer
// the `path` of `sessions.export`: a folder is not the file of an
// export (``changedPairs``).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A tool whose table gives `dir` to two of its parameters.
struct TwoFolderTool: NounAliasedTool {
    /// The arguments of the tool.
    @Generable
    struct Arguments {
        /// The path of a file, or `nil` for none.
        @Guide(description: "A path.")
        var path: String?

        /// The folder that the work runs in, or `nil` for none.
        @Guide(description: "A folder.")
        var workingDirectory: String?
    }

    /// The name of the tool.
    let name = "twoFolders"

    /// The description of the tool.
    let description = "Takes a path and a folder."

    /// A table that gives `dir` to `path` and to `workingDirectory`.
    let aliasTable = NounAliasTable(
        singular: "folder", plural: "folders",
        parameters: ["path": ["dir", "file"], "workingDirectory": ["dir", "cwd"]])

    /// The verb of the tool.
    let aliasVerb = "run"

    /// Gives the two arguments back.
    ///
    /// - Parameter arguments: The arguments.
    /// - Returns: The path and the folder.
    func call(arguments: Arguments) async throws -> String {
        "\(arguments.path ?? "none") \(arguments.workingDirectory ?? "none")"
    }
}

/// A tool of the host with an optional `path` and no alias table.
private struct HostPathTool: Tool {
    /// The arguments of the tool.
    @Generable
    struct Arguments {
        /// The path, or `nil` for none.
        @Guide(description: "A path.")
        var path: String?
    }

    /// The name of the tool.
    let name = "hostPath"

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

/// Tests that the renames of the arguments from the alias tables keep each
/// old alias of a verb of this package.
@Suite("SharedArgumentAliasTests", .ownsTemporaryDirectories)
struct SharedArgumentAliasTests {

    /// The names that each tool took for a parameter: the old
    /// `ToolInvoker.argumentSynonyms`.
    static let oldGeneralAliases: [String: [String]] = [
        "path": ["file", "filepath", "filename", "dir", "directory", "folder", "dirpath", "pathname"],
        "pattern": ["query", "regex", "regexp", "search", "expression"],
        "command": ["cmd", "script", "commandline"],
        "workingDirectory": ["cwd", "dir", "directory", "workdir", "workingdir", "cd"],
        "ref": ["sha", "commit", "rev", "revision"],
        "rev": ["sha", "commit", "ref", "revision"],
    ]

    /// The names that only the verbs of `tools.files` took: the old
    /// `FileNames.argumentAliases`.
    static let oldFileAliases: [String: [String]] = [
        "path": [
            "id", "fileid", "filepath", "file", "filename", "dir", "directory", "dirpath", "folder", "pathname",
        ],
        "content": ["text"],
        "pattern": ["expression", "query", "regex", "regexp", "search"],
        "find": ["oldtext", "oldstring", "old", "search", "from", "before", "original"],
        "replace": ["newtext", "newstring", "new", "to", "after", "replacement"],
    ]

    /// One old alias of one parameter of one verb.
    struct OldArgumentAlias: Sendable, CustomTestStringConvertible {
        /// The path of the verb, for example `files.read`.
        let verb: String

        /// The alias, as the old list wrote it.
        let alias: String

        /// The parameter that the alias renamed to.
        let parameter: String

        /// The verb, the alias and the parameter, for the test report.
        var testDescription: String { "\(verb): \(alias) → \(parameter)" }
    }

    /// One group of verbs of this package: the name of the group, and the
    /// function that makes its verbs over a root folder.
    struct VerbGroup: Sendable {
        /// The name of the group, the first part of the path of each verb.
        let name: String

        /// Makes the verbs of the group over a root folder.
        let make: @Sendable (URL) throws -> [any Tool]
    }

    /// The groups of verbs of this package.
    static let verbGroups = [
        VerbGroup(name: "files") {
            try codeModeVerbs(of: FilesCapability(root: $0, deniedPaths: .none, folderWatch: .testProcessWatcher).tools)
        },
        VerbGroup(name: "shell") {
            try codeModeVerbs(of: ShellCapability(storeDirectory: $0.appendingPathComponent(".shell")).tools)
        },
        VerbGroup(name: SessionsTool.toolName) { _ in
            try codeModeVerbs(of: SessionsTool(directory: InMemorySessionDirectory()))
        },
        VerbGroup(name: MCPServersTool.toolName) { _ in try codeModeVerbs(of: try serversTool()) },
    ]

    /// The verbs of this package, by the path of each one.
    ///
    /// - Returns: Each verb of code mode of `tools.files`, `tools.shell`,
    ///   `tools.sessions` and `tools.mcpServers`.
    /// - Throws: What the shell capability throws for its store.
    static func verbs() throws -> [String: any Tool] {
        try verbs(of: verbGroups)
    }

    /// One verb of this package. The function makes only the group of the
    /// verb: a case that reads one verb does not make the verbs of each
    /// other group.
    ///
    /// - Parameter path: The path of the verb, for example `files.read`.
    /// - Returns: The verb, or `nil` when its group has no verb with the path.
    /// - Throws: What the shell capability throws for its store.
    static func verb(_ path: String) throws -> (any Tool)? {
        let group = path.prefix { $0 != "." }
        return try verbs(of: verbGroups.filter { $0.name == group })[path]
    }

    /// The verbs of some groups, by the path of each one.
    ///
    /// - Parameter groups: The groups.
    /// - Returns: The verbs of the groups.
    /// - Throws: What the shell capability throws for its store.
    private static func verbs(of groups: [VerbGroup]) throws -> [String: any Tool] {
        let root = TestSupport.makeTemporaryDirectory(named: "shared-argument-aliases")
        var verbs: [String: any Tool] = [:]
        for group in groups {
            for tool in try group.make(root) {
                verbs["\(group.name).\(tool.name)"] = tool
            }
        }
        return verbs
    }

    /// The MCP servers tool over an empty registry.
    ///
    /// - Returns: The tool.
    /// - Throws: What the tool throws when it makes its operations.
    private static func serversTool() throws -> MCPServersTool {
        try MCPServersTool(registry: MCPServerRegistry(storage: InMemoryMCPServerStorage([]))) { _ in true }
    }

    /// The verbs of code mode of a tool with operations: one verb for each
    /// operation, as the registry mounts them.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The verbs.
    /// - Throws: What a verb throws for its schema.
    private static func codeModeVerbs(of tool: any OperationDescribing) throws -> [any Tool] {
        try tool.operationDescriptors.map { try OperationVerbTool(parent: tool, descriptor: $0) }
    }

    /// The verbs of code mode of the tools of a capability: the verbs of each
    /// noun tool, and each other tool as it is.
    ///
    /// - Parameter tools: The tools of the capability.
    /// - Returns: The verbs.
    /// - Throws: What a verb throws for its schema.
    private static func codeModeVerbs(of tools: [any Tool]) throws -> [any Tool] {
        try tools.flatMap { tool -> [any Tool] in
            guard let operations = tool as? any OperationDescribing else {
                return [tool]
            }
            return try codeModeVerbs(of: operations)
        }
    }

    /// The old aliases of one verb, by the parameter.
    ///
    /// - Parameter path: The path of the verb.
    /// - Returns: The general aliases, and the aliases that the verb took.
    private static func oldAliases(of path: String) -> [String: [String]] {
        let own = path.hasPrefix("files.") ? oldFileAliases : [:]
        return oldGeneralAliases.merging(own, uniquingKeysWith: +)
    }

    /// The names of the parameters of a verb, from its schema.
    ///
    /// - Parameter tool: The verb.
    /// - Returns: The names.
    private static func parameters(of tool: any Tool) -> Set<String> {
        struct Schema: Decodable {
            let properties: [String: AnyDecodable]?
        }
        struct AnyDecodable: Decodable {}
        let schema = (try? JSONEncoder().encode(tool.parameters)).flatMap { data in
            try? JSONDecoder().decode(Schema.self, from: data)
        }
        return Set(schema?.properties.map { Array($0.keys) } ?? [])
    }

    /// The old pairs that change on purpose: a name of a folder is not the
    /// file of an export.
    static let changedPairs = FileNames.folderNameAliases.map { alias in
        OldArgumentAlias(verb: "sessions.export", alias: alias.lowercased(), parameter: "path")
    }

    @Test("a name of a folder is not the path of the export of a session", arguments: changedPairs)
    func eachChangedPairDoesNotRename(_ pair: OldArgumentAlias) throws {
        let tool = try #require(try Self.verb(pair.verb))

        let renamed = try ToolInvoker.renamingArguments(Self.arguments([pair.alias: "x"]), for: tool)

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        #expect(Set(properties.keys) == [pair.alias])
    }

    /// Each old alias of each verb that renamed to one parameter: an alias
    /// of exactly one parameter of the verb, that is no parameter of the
    /// verb.
    static let oldPairs: [OldArgumentAlias] = {
        guard let verbs = try? verbs() else {
            return []
        }
        return verbs.sorted { $0.key < $1.key }.flatMap { path, tool -> [OldArgumentAlias] in
            let parameters = Self.parameters(of: tool)
            let aliases = oldAliases(of: path)
            let names = Set(parameters.flatMap { aliases[$0] ?? [] })
            return names.sorted().compactMap { alias -> OldArgumentAlias? in
                let lowered = Set(parameters.map { $0.lowercased() })
                let targets = parameters.filter { aliases[$0]?.contains(alias) == true }
                guard !lowered.contains(alias), targets.count == 1, let target = targets.first,
                    !changedPairs.contains(where: { $0.verb == path && $0.alias == alias })
                else {
                    return nil
                }
                return OldArgumentAlias(verb: path, alias: alias, parameter: target)
            }
        }
    }()

    @Test("there are old pairs to compare")
    func thereAreOldPairs() {
        #expect(!Self.oldPairs.isEmpty)
    }

    @Test("each old alias renames to the same parameter", arguments: oldPairs)
    func eachOldAliasRenames(_ pair: OldArgumentAlias) throws {
        let tool = try #require(try Self.verb(pair.verb))
        let content = GeneratedContent(
            kind: .structure(properties: [pair.alias: GeneratedContent(kind: .string("x"))], orderedKeys: [pair.alias]))

        let renamed = try ToolInvoker.renamingArguments(content, for: tool)

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        #expect(Set(properties.keys) == [pair.parameter])
    }

    /// Makes the arguments of a call.
    ///
    /// - Parameter fields: The arguments, by name, each a text.
    /// - Returns: The arguments.
    private static func arguments(_ fields: KeyValuePairs<String, String>) -> GeneratedContent {
        let properties = Dictionary(
            uniqueKeysWithValues: fields.map { ($0.key, GeneratedContent(kind: .string($0.value))) })
        return GeneratedContent(kind: .structure(properties: properties, orderedKeys: fields.map(\.key)))
    }

    @Test("a name that is an alias of two parameters stops the call with a corrective that names the two")
    func anAmbiguousAliasGivesTheCorrective() {
        #expect(throws: ToolInvokerError(
            kind: .invalidArguments, field: "dir", message: "dir can mean path or workingDirectory; give one of them."
        )) {
            try ToolInvoker.renamingArguments(Self.arguments(["dir": "src"]), for: TwoFolderTool())
        }
    }

    @Test("the corrective stops the call before the tool runs, and names no ignored key")
    func theCorrectiveStopsTheCall() async throws {
        let error = await #expect(throws: ToolInvokerError.self) {
            try await ToolInvoker.invoke(TwoFolderTool(), content: Self.arguments(["dir": "src"]), binding: nil)
        }

        #expect(error?.message == "dir can mean path or workingDirectory; give one of them.")
    }

    @Test("an alias of two parameters is the one parameter that the call does not give")
    func anAmbiguousAliasNamesTheAbsentParameter() async throws {
        let output = try await ToolInvoker.invoke(
            TwoFolderTool(), content: Self.arguments(["path": "a.txt", "dir": "src"]), binding: nil)

        #expect(output == "a.txt src")
    }

    @Test("a tool with no alias table takes no alias: file is not its path")
    func aToolWithNoTableTakesNoAlias() throws {
        let renamed = try ToolInvoker.renamingArguments(Self.arguments(["file": "a.txt"]), for: HostPathTool())

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        #expect(Set(properties.keys) == ["file"])
    }

    @Test("a tool with no alias table takes its own name in another case")
    func aToolWithNoTableTakesItsNameInAnotherCase() throws {
        let renamed = try ToolInvoker.renamingArguments(Self.arguments(["PATH": "a.txt"]), for: HostPathTool())

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        #expect(Set(properties.keys) == ["path"])
    }

    @Test("a name that is an alias of two parameters is the one that no other name of the call claims")
    func anAmbiguousAliasWaitsForTheOtherNames() async throws {
        let output = try await ToolInvoker.invoke(
            TwoFolderTool(), content: Self.arguments(["file": "a.txt", "dir": "src"]), binding: nil)

        #expect(output == "a.txt src")
    }

    /// The edit of `tools.files` takes `content` too, thus `text` is its
    /// `content`, and the edit answers the correction of its two forms.
    @Test("a call that gives find in another case gives text to the content of an edit")
    func findInAnotherCaseGivesTextToTheContent() throws {
        let edit = try #require(try Self.verb("files.edit"))
        let call = Self.arguments(["path": "a.txt", "Find": "a", "replace": "b", "text": "c"])

        let renamed = try ToolInvoker.renamingArguments(call, for: edit)

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        #expect(Set(properties.keys) == ["path", "find", "replace", "content"])
    }

    @Test(
        "a call with file and filePath uses file in each verb with a path",
        arguments: ["files.read", "sessions.export"])
    func fileComesBeforeFilePath(_ path: String) throws {
        let verb = try #require(try Self.verb(path))
        let call = Self.arguments(["file": "first.txt", "filePath": "second.txt"])

        let renamed = try ToolInvoker.renamingArguments(call, for: verb)

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        guard case .string(let value)? = properties["path"]?.kind else {
            Issue.record("the call has no text path: \(properties)")
            return
        }
        #expect(value == "first.txt")
    }

    @Test("files.exists takes file before filePath too")
    func existsTakesFileBeforeFilePath() async throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "shared-path-order"))
        try Data("x".utf8).write(to: root.appendingPathComponent("first.txt"))
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()

        let output = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(
                code: #"return String(await tools.files.exists({ file: "first.txt", filePath: "absent.txt" }));"#))

        #expect(output.contains("true"), "output: \(output)")
    }

    /// The edit of `tools.files` takes `content` too, thus `text` is its
    /// `content`, and the edit answers the correction of its two forms.
    @Test("a call that gives find by an alias gives text to the content of an edit")
    func findByAnAliasGivesTextToTheContent() throws {
        let edit = try #require(try Self.verb("files.edit"))
        let call = Self.arguments(["path": "a.txt", "oldText": "a", "newText": "b", "text": "c"])

        let renamed = try ToolInvoker.renamingArguments(call, for: edit)

        guard case .structure(let properties, _) = renamed.kind else {
            Issue.record("the arguments are no structure")
            return
        }
        #expect(Set(properties.keys) == ["path", "find", "replace", "content"])
    }
}
