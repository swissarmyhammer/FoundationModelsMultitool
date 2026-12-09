// `FilesConformanceTests` — the verbs of `tools.files` and the `files` GraphQL
// endpoint conform to the catalog contract of the noun `file` (TestudoApp
// D250, D251), and each write verb and its mutation do the same work on the
// disk.
//
// Each case uses its own temporary session folders.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Operations
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The verbs of `tools.files` as one tool with operations, for the catalog
/// check of the toolkit.
///
/// Each verb is a tool of its own, and the check reads the descriptors of one
/// tool. This type has the descriptors only: the names come from the schemas
/// of the verbs, and the aliases are the aliases that ``ToolInvoker`` accepts
/// for each verb.
private struct FileVerbsTool: OperationDescribing {
    /// The refusal of a call: the check reads the descriptors and calls
    /// nothing.
    struct NotCallable: Error {}

    /// The schema of a verb, as far as the check reads it.
    private struct Schema: Decodable {
        /// One property of the schema.
        struct Property: Decodable {}

        /// The properties, by name.
        let properties: [String: Property]

        /// The names of the required properties.
        let required: [String]?
    }

    let name = "files"
    let description = "The verbs of tools.files."
    let operationDescriptors: [OperationDescriptor]

    /// Makes the tool from the verbs of the files capability.
    ///
    /// - Parameter verbs: The verbs.
    /// - Throws: What the encoder and the decoder of a schema throw.
    init(verbs: [any Tool]) throws {
        operationDescriptors = try FileNames.operations.map { operation in
            let verb = try #require(verbs.first { $0.name == operation.toolVerb })
            let noun = operation.verb == "list" ? FileNames.file.plural : FileNames.file.singular
            return OperationDescriptor(
                verb: operation.verb, noun: noun, opString: "\(operation.verb) \(noun)",
                description: verb.description, parameters: try Self.parameters(of: verb))
        }
    }

    /// Reads the parameters of a verb.
    ///
    /// - Parameter verb: The verb.
    /// - Returns: The parameters, in alphabetical order.
    /// - Throws: What the encoder and the decoder of a schema throw.
    static func parameters(of verb: any Tool) throws -> [OperationParameterDescriptor] {
        let schema = try JSONDecoder().decode(Schema.self, from: JSONEncoder().encode(verb.parameters))
        let names = schema.properties.keys.sorted()
        let renames = (verb as? any NounAliasedTool).map { aliased in
            OperationResolver().argumentRenames(
                verb: aliased.aliasVerb, parameters: names, declaredAliases: aliased.declaredArgumentAliases,
                in: aliased.aliasTable
            ).renames
        }
        return names.map { name in
            let aliases = Set((renames ?? [:]).filter { $0.value == name }.keys)
            return OperationParameterDescriptor(
                name: name, type: .string, required: schema.required?.contains(name) ?? false, description: "",
                aliases: aliases.sorted(), allowedValues: nil)
        }
    }

    func call(arguments: GeneratedContent) async throws -> String {
        throw NotCallable()
    }

    func perform(_ arguments: GeneratedContent) async throws -> String {
        throw NotCallable()
    }
}

/// The conformance tests of the noun `file`.
@Suite("FilesConformanceTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesConformanceTests {

    /// A session folder and its endpoint.
    typealias Setup = FilesGraphTests.Setup

    // MARK: - The catalog contract

    /// The name that only the verb `read` has.
    private static let readFormat: Set<GraphQLCatalogOneSidedName> = [
        GraphQLCatalogOneSidedName(
            "format", onlyIn: .tool, reason: "the line anchors for a model; a client selects the field text"),
    ]

    @Test("the verbs and the endpoint conform to the catalog contract")
    func theNounConforms() async throws {
        let setup = Setup()
        let tool = try FileVerbsTool(verbs: FilesCapability(root: setup.root).tools)

        let problems = await GraphQLCatalogConformance.problems(
            tool: tool, endpoint: setup.graph, noun: FileNames.file, columns: [.content],
            oneSided: Self.readFormat)

        let known = Self.pageProblems.union(Self.filterProblems).union(Self.verbProblems)
        #expect(problems.filter { !known.contains($0) } == [])
        withKnownIssue("The old verbs read, write and edit take path: card 01M9B5X64DK068DCEC7DGYHW6Q") {
            #expect(problems.filter(Self.verbProblems.contains) == [])
        }
        withKnownIssue("Query.files and list files give no page yet: card 01M98QZ8DYPXPNPG8R693TYABS") {
            #expect(problems.filter(Self.pageProblems.contains) == [])
        }
        withKnownIssue("list files: no filter yet, card 01M98QZ8DYPXPNPG8R693TYABS") {
            #expect(problems.filter(Self.filterProblems.contains) == [])
        }
    }

    /// The problems of the old check that the files break of step 3 (card
    /// 01M9B5X64DK068DCEC7DGYHW6Q) makes: `Query.file`, `addFile` and
    /// `updateFile` take the `id` of the group form, and the old verbs `read`,
    /// `write` and `edit` keep `path`, `offset` and `limit` until they go at
    /// step 5. `removeFile` keeps `path` too: the alias `id` of `path` went
    /// with the strict GraphQL document (Extras SHARED-SURFACES, "GraphQL is
    /// strict"), so its input has no field `id`. Only these exact texts are
    /// known: each other problem fails the test, and the known issue fails
    /// when the verbs go.
    private static let verbProblems: Set = [
        "The field Mutation.removeFile has no input field id.",
        "The parameter limit of show file has no argument of the same name in Query.file.",
        "The parameter offset of show file has no argument of the same name in Query.file.",
        "The parameter path of show file has no argument of the same name in Query.file.",
        "The argument id of Query.file has no parameter of the same name in show file.",
        "The parameter path of add file has no input field of the same name in Mutation.addFile.",
        "The input field id of Mutation.addFile has no parameter of the same name in add file.",
        "The parameter path of edit file has no input field of the same name in Mutation.updateFile.",
        "The input field id of Mutation.updateFile has no parameter of the same name in edit file.",
    ]

    /// The problems of the filter check of Extras 67aeb60 (K2) that stay
    /// until the list of files takes the query text `filter` (card
    /// 01M98QZ8DYPXPNPG8R693TYABS). Only these exact texts are known: each
    /// other problem fails the test, and the known issue fails when the
    /// filter comes.
    private static let filterProblems: Set = [
        "The operation list files has no parameter filter.",
        "The field Query.files has no argument filter.",
        "The field unknownKeys of FilePage is not [String!]!.",
    ]

    /// The problems of the page check of Extras dec6769 that stay until the
    /// list of files gives pages (card 01M98QZ8DYPXPNPG8R693TYABS). Only these
    /// exact texts are known: each other problem fails the test, and the known
    /// issue fails when the page comes.
    private static let pageProblems: Set = [
        "The field Query.files has no argument first.",
        "The field Query.files has no argument after.",
        "The field Query.files does not give a non-null FilePage.",
        "The operation list files has no parameter limit.",
        "The operation list files has no parameter cursor.",
    ]

    /// The verbs whose work a mutation does.
    static let writeVerbs = FileNames.operations.filter { $0.field?.root == "Mutation" }.map(\.toolVerb)

    @Test("each mutation takes the parameters of its verb, and no more", arguments: writeVerbs)
    func eachMutationTakesTheParametersOfItsVerb(_ toolVerb: String) throws {
        let setup = Setup()
        let field = try #require(FileNames.operations.first { $0.toolVerb == toolVerb }?.field)
        let verb = try #require(FilesCapability(root: setup.root).tools.first { $0.name == toolVerb })
        let mutations = try #require(try buildSchema(source: setup.graph.schema).mutationType).fields()
        let input = try #require(mutations[field.name]?.args["input"])
        let inputType = try #require(getNamedType(type: input.type) as? GraphQLInputObjectType)

        // The input names the path of the file `id`, the key of the group form.
        let fields = try inputType.fields().keys.map { name in
            name == NounAliasTable.idParameter ? FileNames.key : name
        }
        #expect(try Set(fields) == Set(FileVerbsTool.parameters(of: verb).map(\.name)))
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

    /// A call of each write verb, over the files of ``makeSetup()``. The edit
    /// has its two forms.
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
            verb: "delete", mutation: "removeFile", parameters: #"{ path: "a.txt" }"#, paths: ["full", "full/b.txt"],
            text: nil),
        WriteCase(
            verb: "patch", mutation: "patchFiles",
            parameters:
                #"{ patch: "*** Begin Patch\n*** Add File: p.txt\n+new\n*** Delete File: a.txt\n*** End Patch\n" }"#,
            selection: "status", paths: ["full", "full/b.txt", "p.txt"], text: nil),
        WriteCase(
            verb: "makeDirectory", mutation: "addFolder", parameters: #"{ path: "one/two", parents: true }"#,
            selection: "path", paths: ["a.txt", "full", "full/b.txt", "one", "one/two"]),
        WriteCase(
            verb: "removeDirectory", mutation: "removeFolder", parameters: #"{ path: "full", recursive: true }"#,
            paths: ["a.txt"]),
    ]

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
        let registry = try MultiTool.Builder(mode: .open).withFiles(root: tool.root).buildRegistry()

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
