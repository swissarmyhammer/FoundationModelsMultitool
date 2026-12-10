import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

// MARK: - One verb of each noun tool, as a snippet calls it
//
// The `files`, `shell`, `web`, `sessions` and `mcpServers` operation tools of
// this package go into a registry through `withOperationTool(noun:tool:)`.
// The registry then gives one `OperationVerbTool` for each operation, and a
// snippet calls it as `tools.<noun>.<verb>(…)`, with no `op`. A witness of an
// inner call and the check of the host must see the declared operation of
// such a call. `InnerCallWitnessOpTests` and `InnerCallCheckTests` read the
// cases here.

/// One verb of a noun tool: the call of a snippet, and the declared operation
/// that the call runs.
struct NounVerbCall: Sendable, CustomTestStringConvertible {
    /// The path of the verb in `tools`, for example `files.edit`.
    let path: String

    /// The arguments of the call, as JavaScript object text.
    let arguments: String

    /// The declared op of the operation, for example `edit file`.
    let operation: String

    /// The declared op, so that a failed case reads plainly.
    var testDescription: String { operation }

    /// The snippet that makes the call one time. An error of the call does
    /// not stop the run: the witness and the check see the call before the
    /// tool runs.
    var snippet: String {
        "try { await tools.\(path)(\(arguments)); } catch (error) {} return 1;"
    }
}

/// The noun tools of the package, each under its own noun, and one verb call
/// of each.
enum NounVerbCallFixtures {
    /// The name of the temporary folders of the cases.
    static let directoryName = "NounVerbCallFixtures"

    /// The file that a snippet of the tests reads and edits.
    static let seededFileName = "code.txt"

    /// The content of ``seededFileName``: three lines, and the edit finds the
    /// middle one.
    static let seededContent = "one\ntwo\nthree\n"

    /// The text that the edit finds.
    static let findText = "two"

    /// The text that replaces ``findText``.
    static let replacementText = "TWO"

    /// One call of each noun tool. Each case builds a new registry over a new
    /// folder (``makeBuilder(root:)``), so a call of one case does not reach another
    /// case. The edit changes the seeded file, and the shell command runs a
    /// program that does nothing. The web has no provider, the message has no
    /// target, and the user refuses the new MCP server.
    static let calls = [
        NounVerbCall(
            path: "files.edit",
            arguments: #"{ path: "\#(seededFileName)", find: ["\#(findText)"], replace: ["\#(replacementText)"] }"#,
            operation: "edit file"),
        NounVerbCall(path: "shell.run", arguments: #"{ command: "true" }"#, operation: "run shell"),
        NounVerbCall(path: "web.search", arguments: #"{ query: "swift" }"#, operation: "search web"),
        NounVerbCall(
            path: "sessions.sendMessage", arguments: #"{ to: "@nobody", message: "hi" }"#, operation: "send message"),
        NounVerbCall(
            path: "mcpServers.add", arguments: #"{ id: "probe", command: "/usr/bin/true" }"#,
            operation: "add mcp server"),
    ]

    /// A builder that holds the five noun tools, each through
    /// `withOperationTool(noun:tool:)` under the name of the tool, over a new
    /// temporary folder with ``seededFileName`` in it.
    ///
    /// - Parameter root: The root folder of the files and the shell. The default is a new temporary folder.
    /// - Returns: The builder.
    /// - Throws: What the seed write or a tool throws.
    static func makeBuilder(
        root: URL = TestSupport.makeTemporaryDirectory(named: directoryName)
    ) throws -> MultiTool.Builder {
        try seed(root)
        let shellStore = try ShellStore(storeDirectory: TestSupport.makeTemporaryDirectory(named: directoryName))
        let tools: [any OperationDescribing] = [
            try FilesTool(root: root, deniedPaths: .none),
            try ShellTool(store: shellStore, defaultWorkingDirectory: root),
            try WebTool(configuration: WebConfiguration(providers: [])),
            try SessionsTool(directory: InMemorySessionDirectory()),
            try MCPServersTool(registry: MCPServerRegistry(storage: InMemoryMCPServerStorage([]))) { _ in false },
        ]
        return tools.reduce(MultiTool.Builder(mode: .open)) { builder, tool in
            builder.withOperationTool(noun: tool.name, tool: tool)
        }
    }

    /// Writes ``seededFileName`` with ``seededContent`` in a folder.
    ///
    /// - Parameter root: The folder.
    /// - Throws: What the write throws.
    static func seed(_ root: URL) throws {
        try Data(seededContent.utf8).write(to: root.appendingPathComponent(seededFileName, isDirectory: false))
    }
}
