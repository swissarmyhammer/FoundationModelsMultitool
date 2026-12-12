// `HostToolArgumentAliasTests` — a tool with no alias table of a noun (a tool
// of the host, a tool of a connected MCP server) takes the shared argument
// names (`file`, `filePath`, `dir`, `cwd` and the others) with the
// `ArgumentAliasTable` of Extras (card ^hty67g9).

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP
import MCPTestServer
import Testing

@testable import FoundationModelsMultitool

/// A tool of the host with a `path`.
private struct PathHostTool: FoundationModels.Tool {
    /// The arguments of the tool.
    @Generable
    struct Arguments {
        /// The path, or `nil` for none.
        @Guide(description: "A path.")
        var path: String?
    }

    /// The name of the tool.
    let name = "pathHost"

    /// The description of the tool.
    let description = "Takes a path."

    /// Gives the path back.
    ///
    /// - Parameter arguments: The path.
    /// - Returns: The path, or `none`.
    func call(arguments: Arguments) async throws -> String {
        arguments.path ?? "none"
    }
}

/// A tool of the host that declares `file` beside `path`.
private struct FileHostTool: FoundationModels.Tool {
    /// The arguments of the tool.
    @Generable
    struct Arguments {
        /// The file, or `nil` for none.
        @Guide(description: "A file.")
        var file: String?

        /// The path, or `nil` for none.
        @Guide(description: "A path.")
        var path: String?
    }

    /// The name of the tool.
    let name = "fileHost"

    /// The description of the tool.
    let description = "Takes a file and a path."

    /// Gives the two arguments back.
    ///
    /// - Parameter arguments: The file and the path.
    /// - Returns: The file and the path.
    func call(arguments: Arguments) async throws -> String {
        "\(arguments.file ?? "none") \(arguments.path ?? "none")"
    }
}

/// A tool of the host that declares a `path` and a `workingDirectory`.
private struct PathAndFolderHostTool: FoundationModels.Tool {
    /// The arguments of the tool.
    @Generable
    struct Arguments {
        /// The path, or `nil` for none.
        @Guide(description: "A path.")
        var path: String?

        /// The folder, or `nil` for none.
        @Guide(description: "A folder.")
        var workingDirectory: String?
    }

    /// The name of the tool.
    let name = "pathAndFolderHost"

    /// The description of the tool.
    let description = "Takes a path and a folder."

    /// Gives the two arguments back.
    ///
    /// - Parameter arguments: The path and the folder.
    /// - Returns: The path and the folder.
    func call(arguments: Arguments) async throws -> String {
        "\(arguments.path ?? "none") \(arguments.workingDirectory ?? "none")"
    }
}

/// Tests that a tool with no table of a noun reads the shared names.
@Suite("HostToolArgumentAliasTests")
struct HostToolArgumentAliasTests {

    /// The name of the tool of the MCP server.
    private static let mcpToolName = "readDocument"

    /// Makes the arguments of a call.
    ///
    /// - Parameter fields: The arguments, in order, each a text.
    /// - Returns: The arguments.
    private static func arguments(_ fields: KeyValuePairs<String, String>) -> GeneratedContent {
        GeneratedContent(
            kind: .structure(
                properties: Dictionary(
                    fields.map { ($0.key, GeneratedContent(kind: .string($0.value))) }) { first, _ in first },
                orderedKeys: fields.map(\.key)))
    }

    /// The arguments of a call after the renames.
    ///
    /// - Parameters:
    ///   - fields: The arguments of the call.
    ///   - tool: The tool of the call.
    /// - Returns: The names and the values.
    /// - Throws: What the renames throw.
    private static func renamed(
        _ fields: KeyValuePairs<String, String>, for tool: any FoundationModels.Tool
    ) throws -> [String: String] {
        let content = try ToolInvoker.renamingArguments(arguments(fields), for: tool)
        guard case .structure(let properties, _) = content.kind else {
            Issue.record("the arguments are no structure")
            return [:]
        }
        return properties.compactMapValues { value in
            guard case .string(let text) = value.kind else { return nil }
            return text
        }
    }

    @Test(
        "a host tool with a path takes each name of a file and of a folder for its path",
        arguments: ["file", "filePath", "file_path", "FILENAME", "pathname", "dir", "directory", "folder"])
    func aHostToolTakesTheSharedNamesForItsPath(_ alias: String) throws {
        let renamed = try Self.renamed([alias: "a.txt"], for: PathHostTool())

        #expect(renamed == ["path": "a.txt"])
    }

    @Test("a host tool that declares file keeps it, and file is not its path")
    func aHostToolKeepsADeclaredFile() throws {
        let renamed = try Self.renamed(["file": "a.txt"], for: FileHostTool())

        #expect(renamed == ["file": "a.txt"])
    }

    @Test("a host tool that declares file and path keeps the two apart")
    func aHostToolKeepsDeclaredFileAndPathApart() throws {
        let renamed = try Self.renamed(["file": "a.txt", "filePath": "b.txt"], for: FileHostTool())

        #expect(renamed == ["file": "a.txt", "path": "b.txt"])
    }

    @Test("two names of the path with different values are refused with CONFLICTING_PARAMETER")
    func twoDifferentValuesAreRefused() throws {
        let error = #expect(throws: ToolInvokerError.self) {
            try Self.renamed(["file": "a.txt", "filePath": "b.txt"], for: PathHostTool())
        }

        #expect(error.map { ToolInvokerRefusal($0).code } == "CONFLICTING_PARAMETER")
    }

    @Test("two names of the path with the same value are one path")
    func twoEqualValuesAreOnePath() throws {
        let renamed = try Self.renamed(["file": "a.txt", "filePath": "a.txt"], for: PathHostTool())

        #expect(renamed == ["path": "a.txt"])
    }

    @Test("an argument that no table knows stays as the call wrote it")
    func anUnknownArgumentIsUntouched() throws {
        let renamed = try Self.renamed(["file": "a.txt", "colour": "red"], for: PathHostTool())

        #expect(renamed == ["path": "a.txt", "colour": "red"])
    }

    @Test("a shared name of a parameter that the tool does not declare stays as the call wrote it")
    func aNameOfAnUndeclaredParameterIsUntouched() throws {
        let renamed = try Self.renamed(["cwd": "src"], for: PathHostTool())

        #expect(renamed == ["cwd": "src"])
    }

    @Test("a host tool with a working directory takes cwd for it")
    func aHostToolTakesCwd() throws {
        let renamed = try Self.renamed(["cwd": "src"], for: PathAndFolderHostTool())

        #expect(renamed == ["workingDirectory": "src"])
    }

    @Test("a name of the path and of the folder stands for none, and the call says so")
    func aNameOfTwoParametersIsReported() async throws {
        let (output, notes) = try await ToolInvoker.invokeNoting(
            PathAndFolderHostTool(), content: Self.arguments(["path": "a.txt", "dir": "src"]), binding: nil)

        #expect(output == "a.txt none")
        #expect(notes.count == 1)
        #expect(notes.first?.contains("dir") == true)
    }

    @Test("a call that uses no repeated name has no note about one")
    func aCallWithNoRepeatedNameHasNoNote() async throws {
        let (_, notes) = try await ToolInvoker.invokeNoting(
            PathAndFolderHostTool(), content: Self.arguments(["file": "a.txt", "cwd": "src"]), binding: nil)

        #expect(notes.isEmpty)
    }

    @Test("a tool of an MCP server that declares path takes filepath")
    func anMCPToolTakesFilepath() async throws {
        let (scripted, server) = try await MCPTestSupport.connectedMCPServer(serving: [], name: "alias-server")
        try await MCPTestSupport.withConnection(of: server) {
            let entry = try MCPCatalogEntry(
                tool: MCP.Tool(
                    name: Self.mcpToolName, description: nil,
                    inputSchema: JSONSchemaBuilder.object(properties: ["path": JSONSchemaBuilder.string()])))
            let tool = MCPTool(entry: entry, server: server)

            let renamed = try Self.renamed(["filepath": "a.txt"], for: tool)

            #expect(renamed == ["path": "a.txt"])
        }
        withExtendedLifetime(scripted) {}
    }

    @Test("a tool of a noun keeps its own table: its aliases still rename, and the shared list adds none")
    func aNounToolIsUnchanged() throws {
        let tool = TwoFolderTool()

        let renamed = try Self.renamed(["file": "a.txt", "cwd": "src"], for: tool)

        #expect(renamed == ["path": "a.txt", "workingDirectory": "src"])
    }
}
