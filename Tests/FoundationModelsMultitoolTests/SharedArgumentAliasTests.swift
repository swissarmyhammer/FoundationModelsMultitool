// `SharedArgumentAliasTests` — each argument alias that the sandbox took from
// its own lists before the shared alias tables still renames to the same
// parameter of each verb of this package.
//
// The old lists were `ToolInvoker.argumentSynonyms` (each tool took them),
// the aliases of the noun `file` (`FileNames.argumentAliases`) and the
// aliases of `git.blame`. They are text here, as they were in those lists.
// The verbs are the verbs of `tools.files`, `tools.shell` and `tools.git`.
//
// Two changes are intended. A tool with no alias table, for example a tool
// of the host, takes no alias now: only its own names in another case or
// separator. And a name that is an alias of two parameters that a call does
// not give stops the call with a corrective that names the two parameters.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A tool whose table gives `dir` to two of its parameters.
private struct TwoFolderTool: NounAliasedTool {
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

    /// The names that only `git.blame` took: the old `Blame.aliases`.
    static let oldBlameAliases: [String: [String]] = ["startLine": ["offset"]]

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

    /// The verbs of this package, by the path of each one.
    ///
    /// - Returns: Each verb of `tools.files`, `tools.shell` and `tools.git`.
    /// - Throws: What the shell capability throws for its store.
    static func verbs() throws -> [String: any Tool] {
        let root = TestSupport.makeTemporaryDirectory(named: "shared-argument-aliases")
        let groups: [(String, [any Tool])] = [
            ("files", FilesCapability(root: root).tools),
            ("shell", try ShellCapability(storeDirectory: root.appendingPathComponent(".shell")).tools),
            ("git", GitCapability(root: root).tools),
        ]
        var verbs: [String: any Tool] = [:]
        for (group, tools) in groups {
            for tool in tools {
                verbs["\(group).\(tool.name)"] = tool
            }
        }
        return verbs
    }

    /// The old aliases of one verb, by the parameter.
    ///
    /// - Parameter path: The path of the verb.
    /// - Returns: The general aliases, and the aliases that the verb took.
    private static func oldAliases(of path: String) -> [String: [String]] {
        let own =
            path.hasPrefix("files.") ? oldFileAliases : path == "git.blame" ? oldBlameAliases : [:]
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
                guard !lowered.contains(alias), targets.count == 1, let target = targets.first else {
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
        let tool = try #require(try Self.verbs()[pair.verb])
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
}
