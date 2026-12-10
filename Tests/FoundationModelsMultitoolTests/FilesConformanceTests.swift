// `FilesConformanceTests` — each mutation of the `files` GraphQL endpoint
// takes the parameters of its verb of `tools.files`, and each write verb and
// its mutation do the same work on the disk. The group check of the noun
// `file` is in `FilesGraphGroupTests`.
//
// Each case uses its own temporary session folders.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The schema of a verb of `tools.files`, as far as the tests read it.
private struct FileVerbSchema: Decodable {
    /// One property of the schema.
    struct Property: Decodable {}

    /// The properties, by name.
    let properties: [String: Property]

    /// Reads the names of the parameters of a verb.
    ///
    /// - Parameter verb: The verb.
    /// - Returns: The names of the parameters.
    /// - Throws: What the encoder and the decoder of a schema throw.
    static func parameterNames(of verb: any Tool) throws -> Set<String> {
        Set(try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(verb.parameters)).properties.keys)
    }
}

/// The conformance tests of the noun `file`.
@Suite("FilesConformanceTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesConformanceTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    /// Each mutation of the endpoint, with the name of the engine of the
    /// files capability that does its work.
    static let mutationEngines = [
        "addFile": "write", "updateFile": "edit", "patchFiles": "patch", "addFolder": "makeDirectory",
        "removeFile": "delete", "removeFolder": "removeDirectory",
    ]

    /// The engine of the files capability with the name `name`, over `context`.
    ///
    /// - Parameters:
    ///   - name: The `Tool.name` of the engine.
    ///   - context: The context of the engine.
    /// - Returns: The engine, or `nil` for no engine of that name.
    private static func engine(named name: String, over context: FileContext) -> (any Tool)? {
        let engines: [any Tool] = [
            Write(context: context), Edit(context: context), Patch(context: context), MakeDirectory(context: context),
            Delete(context: context), RemoveDirectory(context: context),
        ]
        return engines.first { $0.name == name }
    }

    @Test("each mutation takes the parameters of its engine, and no more", arguments: mutationEngines.keys.sorted())
    func eachMutationTakesTheParametersOfItsVerb(_ mutation: String) throws {
        let setup = Setup()
        let name = try #require(Self.mutationEngines[mutation])
        let verb = try #require(Self.engine(named: name, over: FileContext(root: setup.root, deniedPaths: .none)))
        let mutations = try #require(try buildSchema(source: setup.graph.schema).mutationType).fields()
        let input = try #require(mutations[mutation]?.args["input"])
        let inputType = try #require(getNamedType(type: input.type) as? GraphQLInputObjectType)

        // The input names the path of the file `id`, the key of the group form.
        let fields = try inputType.fields().keys.map { name in
            name == NounAliasTable.idParameter ? FileNames.key : name
        }
        #expect(try Set(fields) == FileVerbSchema.parameterNames(of: verb))
    }

    // MARK: - The same result on the disk

    /// One call of a write verb and of its mutation.
    struct WriteCase: Sendable, CustomTestStringConvertible {
        /// The verb of `tools.files`.
        let verb: String

        /// The mutation.
        let mutation: String

        /// The parameters. An object of a snippet and an input of a document
        /// have the same text.
        let parameters: String

        /// A field of the payload of the mutation.
        var selection = "id"

        /// The paths of the session folder after the call.
        let paths: [String]

        /// The text of `a.txt` after the call, or `nil` for no file.
        var text: String? = "hello\n"

        /// The name of the case in the test report.
        var testDescription: String { "\(verb) and \(mutation): \(parameters)" }

        /// The mutations whose input names the file `id`, where the verb
        /// names it `path`.
        private static let idKeyedMutations: Set = ["addFile", "updateFile"]

        /// The input of the mutation: the parameters, with `id` for the path
        /// of a mutation of ``idKeyedMutations``.
        var input: String {
            guard Self.idKeyedMutations.contains(mutation) else {
                return parameters
            }
            return parameters.replacingOccurrences(of: "path:", with: "id:")
        }
    }

    /// A call of each write verb of `tools.files` whose work a mutation does
    /// too, over the files of ``makeSetup()``. The edit has its three forms:
    /// with `find`, with `content` and with a `patch`.
    static let writeCases = [
        WriteCase(
            verb: "write", mutation: "addFile", parameters: #"{ path: "new.txt", content: "new\n" }"#,
            paths: ["a.txt", "full", "full/b.txt", "new.txt"]),
        WriteCase(
            verb: "edit", mutation: "updateFile", parameters: #"{ path: "a.txt", find: ["hello"], replace: ["bye"] }"#,
            paths: ["a.txt", "full", "full/b.txt"], text: "bye\n"),
        WriteCase(
            verb: "edit", mutation: "updateFile", parameters: #"{ path: "a.txt", content: "new\n" }"#,
            paths: ["a.txt", "full", "full/b.txt"], text: "new\n"),
        WriteCase(
            verb: "edit", mutation: "patchFiles",
            parameters:
                #"{ patch: "*** Begin Patch\n*** Add File: p.txt\n+new\n*** Delete File: a.txt\n*** End Patch\n" }"#,
            selection: "status", paths: ["full", "full/b.txt", "p.txt"], text: nil),
    ]

    /// The verbs of `tools.files` whose work a mutation of ``writeCases``
    /// does too.
    static let writeVerbs = ["write", "edit"]

    /// Makes a session folder with the files `a.txt` and `full/b.txt`.
    ///
    /// - Returns: The setup.
    private static func makeSetup() throws -> Setup {
        let setup = Setup()
        try setup.write("a.txt", text: "hello\n")
        try setup.write("full/b.txt", text: "hello\n")
        return setup
    }

    /// Reads each path of a session folder, with the bytes of each file.
    ///
    /// - Parameter setup: The session folder.
    /// - Returns: The bytes by path, or `nil` for a folder.
    private static func disk(of setup: Setup) throws -> [String: Data?] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: setup.root.path)
        return Dictionary(
            uniqueKeysWithValues: paths.map { path in
                (path, try? Data(contentsOf: setup.root.appendingPathComponent(path)))
            })
    }

    @Test("a write verb and its mutation give the same result on the disk", arguments: writeCases)
    func theVerbAndTheMutationGiveTheSameDisk(_ writeCase: WriteCase) async throws {
        let tool = try Self.makeSetup()
        let endpoint = try Self.makeSetup()
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: tool.root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()

        let answer = try await MultiTool(registry: registry).call(
            arguments: RunCodeArguments(code: "return await tools.files.\(writeCase.verb)(\(writeCase.parameters));"))
        let reply = try await endpoint.run(
            "mutation { \(writeCase.mutation)(input: \(writeCase.input)) { \(writeCase.selection) } }")

        let disk = try Self.disk(of: tool)
        #expect(disk.keys.sorted() == writeCase.paths, "answer: \(answer)")
        #expect(tool.text(of: "a.txt") == writeCase.text, "answer: \(answer)")
        #expect(try Self.disk(of: endpoint) == disk, "errors: \(reply.messages)")
    }

    @Test("each write verb has a case")
    func eachWriteVerbHasACase() {
        #expect(Set(Self.writeCases.map(\.verb)) == Set(Self.writeVerbs))
    }
}
