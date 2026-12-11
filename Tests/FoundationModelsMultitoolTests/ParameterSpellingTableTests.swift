// `ParameterSpellingTableTests` — one rule reads the spellings of each
// parameter of each tool of this package, in code mode and in a direct call
// (card ^cwftyje):
//
// - A key with no value never hides another spelling of the same parameter
//   that has a value.
// - Two spellings with different values give the conflict, which names the
//   two. Two spellings with the same value are accepted.
// - No value is null, or a text of only space. Where an empty text has a
//   meaning, only null is no value.
//
// The tables come from the schema of each verb of a registry with each
// capability, and from the descriptors of each operation tool. So a new verb
// and a new operation are in them with no change of this file.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Operations
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The table of the spellings of each parameter of each tool.
@Suite("ParameterSpellingTableTests", .ownsTemporaryDirectories)
struct ParameterSpellingTableTests {

    // MARK: - The tools

    /// The verbs of a registry with each capability, or the error of its
    /// build. Each test that reads it throws that error.
    private static let builtVerbs = Result { try makeRegistry().tools }

    /// Each verb of `tools.*` of a registry with each capability, by its path.
    ///
    /// - Returns: The verbs.
    /// - Throws: The error of the build of the registry.
    static func verbs() throws -> [String: any Tool] {
        try builtVerbs.get()
    }

    /// The paths of the verbs that have an alias table.
    ///
    /// - Returns: The paths, sorted.
    /// - Throws: The error of the build of the registry.
    static func aliasedVerbPaths() throws -> [String] {
        try verbs().filter { $0.value is any NounAliasedTool }.keys.sorted()
    }

    /// A registry with each capability of this package.
    ///
    /// - Returns: The registry.
    /// - Throws: What a capability throws when it is made.
    private static func makeRegistry() throws -> MultiTool.Registry {
        let root = TestSupport.makeTemporaryDirectory(named: "spelling-table")
        let sessions = try SessionsTool(directory: InMemorySessionDirectory())
        let servers = try serversTool()
        return try MultiTool.Builder(mode: .open)
            .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .withCapability(ShellCapability(storeDirectory: root.appendingPathComponent(".shell")))
            .withGit(root: root, deniedPaths: .none)
            .withEnvironment(context: InjectedEnvironment.context())
            .withCapability(SnapshotsCapability(store: SnapshotStore(directory: root.appendingPathComponent("snap"))))
            .withWeb(configuration: WebConfiguration(providers: []))
            .withSessions(sessions)
            .withOperationTool(noun: servers.name, tool: servers)
            .withAsk(AskTool())
            .buildRegistry()
    }

    /// The `mcpServers` tool over an empty registry.
    ///
    /// - Returns: The tool.
    /// - Throws: What the tool throws when it makes its operations.
    private static func serversTool() throws -> MCPServersTool {
        try MCPServersTool(registry: MCPServerRegistry(storage: InMemoryMCPServerStorage([]))) { _ in false }
    }

    /// Each operation tool of this package, or the error of its build. Each
    /// test that reads it throws that error.
    private static let builtOperationTools = Result { try makeOperationTools() }

    /// Each operation tool of this package, which a model can call directly,
    /// by its name.
    ///
    /// - Returns: The tools.
    /// - Throws: The error of the build of a tool.
    static func operationTools() throws -> [String: any OperationDescribing] {
        Dictionary(uniqueKeysWithValues: try builtOperationTools.get().map { ($0.name, $0) })
    }

    /// Makes each operation tool of this package.
    ///
    /// - Returns: The tools.
    /// - Throws: What a tool throws when it is made.
    private static func makeOperationTools() throws -> [any OperationDescribing] {
        let root = TestSupport.makeTemporaryDirectory(named: "spelling-table-direct")
        return try [
            FilesTool(root: root, deniedPaths: .none),
            ShellTool(
                runner: ShellRunner(
                    state: ShellState(preferredDirectory: root.appendingPathComponent(".shell")),
                    registry: ProcessRegistry())),
            SnapshotsTool(store: SnapshotStore(directory: root.appendingPathComponent("snap"))),
            WebTool(configuration: WebConfiguration(providers: [])),
            SessionsTool(directory: InMemorySessionDirectory()),
            serversTool(),
            AskTool(),
        ]
    }

    // MARK: - The cases

    /// One parameter of one verb of code mode, with each other spelling of it.
    struct VerbParameter: Sendable, CustomTestStringConvertible {
        /// The path of the verb, for example `files.read`.
        let verb: String

        /// The name of the parameter.
        let parameter: String

        /// The aliases of the parameter, and its name in upper case.
        let others: [String]

        /// Whether an empty text is a value of the parameter.
        let acceptsEmptyText: Bool

        /// The verb and the parameter, for the test report.
        var testDescription: String { "\(verb): \(parameter)" }
    }

    /// One parameter of one operation of a direct call, with each other
    /// spelling of it.
    struct OperationParameter: Sendable, CustomTestStringConvertible {
        /// The name of the tool.
        let tool: String

        /// The op string of the operation.
        let opString: String

        /// The name of the parameter.
        let parameter: String

        /// The aliases of the parameter, and its name in upper case.
        let others: [String]

        /// The other required parameters of the operation.
        let otherRequired: [String]

        /// Whether an empty text is a value of the parameter.
        let acceptsEmptyText: Bool

        /// The tool, the operation and the parameter, for the test report.
        var testDescription: String { "\(tool) \(opString): \(parameter)" }
    }

    /// The parameters of code mode whose empty text is a value: an empty
    /// file, a find text that is removed, and an empty side of a diff.
    static let emptyTextVerbParameters: Set<String> = [
        "files.write.content", "files.edit.content", "files.edit.replace", "git.diff.leftText",
        "git.diff.rightText",
    ]

    /// The same parameters in a direct call of an operation tool.
    static let emptyTextOperationParameters: Set<String> = [
        "files write file.content", "files edit file.content", "files edit file.replace",
    ]

    /// Each parameter of each verb of code mode.
    ///
    /// - Returns: The parameters, by the path of their verb.
    /// - Throws: The error of the build of the registry.
    static func verbParameters() throws -> [VerbParameter] {
        try verbs().sorted { $0.key < $1.key }.flatMap { path, tool in parameters(of: tool, at: path) }
    }

    /// Each parameter of one verb of code mode.
    ///
    /// - Parameters:
    ///   - tool: The verb.
    ///   - path: Its path.
    /// - Returns: The parameters.
    private static func parameters(of tool: any Tool, at path: String) -> [VerbParameter] {
        let parameters = SharedArgumentAliasTests.parameters(of: tool).sorted()
        let renames = (tool as? any NounAliasedTool).map { aliased in
            OperationResolver().argumentRenames(
                verb: aliased.aliasVerb, parameters: parameters, declaredAliases: aliased.declaredArgumentAliases,
                in: aliased.aliasTable
            ).renames
        }
        return parameters.map { parameter in
            let aliases = (renames ?? [:]).filter { $0.value == parameter }.map(\.key).sorted()
            return VerbParameter(
                verb: path, parameter: parameter, others: others(of: parameter, aliases: aliases),
                acceptsEmptyText: emptyTextVerbParameters.contains("\(path).\(parameter)"))
        }
    }

    /// Each parameter of each operation of each operation tool.
    ///
    /// - Returns: The parameters, by the name of their tool.
    /// - Throws: The error of the build of a tool.
    static func operationParameters() throws -> [OperationParameter] {
        try operationTools().sorted { $0.key < $1.key }.flatMap { name, tool in
            tool.modelOperationDescriptors.flatMap { operation in
                operation.parameters.map { parameter in
                    OperationParameter(
                        tool: name, opString: operation.opString, parameter: parameter.name,
                        others: others(of: parameter.name, aliases: parameter.aliases),
                        otherRequired: operation.parameters.filter { $0.required && $0.name != parameter.name }
                            .map(\.name),
                        acceptsEmptyText: parameter.acceptsEmptyText)
                }
            }
        }
    }

    /// The other spellings of a parameter.
    ///
    /// - Parameters:
    ///   - parameter: The name of the parameter.
    ///   - aliases: Its aliases.
    /// - Returns: The aliases, and the name in upper case when that is
    ///   another text.
    private static func others(of parameter: String, aliases: [String]) -> [String] {
        let upper = parameter.uppercased()
        return aliases + (upper == parameter || aliases.contains(upper) ? [] : [upper])
    }

    // MARK: - The calls of one case

    /// The values with no meaning for a parameter, unless it accepts an empty
    /// text.
    private static let blanks = [GeneratedContent(kind: .null), GeneratedContent(""), GeneratedContent(" ")]

    /// One call that gives a parameter in two spellings, and what it means.
    private struct Spelled {
        /// The fields of the two spellings.
        let fields: [String: GeneratedContent]

        /// Whether the two spellings give the conflict. Else the call gives
        /// the one value.
        let isConflict: Bool
    }

    /// The calls of one parameter with two spellings.
    ///
    /// - Parameters:
    ///   - parameter: The name of the parameter.
    ///   - others: Its other spellings.
    ///   - acceptsEmptyText: Whether an empty text is a value of it.
    ///   - value: The value that a call gives.
    ///   - otherValue: A different value.
    /// - Returns: For each other spelling: a blank name beside the value, the
    ///   opposite, two equal values and two different values. For each two
    ///   other spellings: two different values.
    private static func calls(
        of parameter: String, others: [String], acceptsEmptyText: Bool, value: GeneratedContent,
        otherValue: GeneratedContent
    ) -> [Spelled] {
        let withTheName = others.flatMap { other -> [Spelled] in
            let blankPairs = blanks.flatMap { blank in
                let isConflict = acceptsEmptyText && blank.kind != .null
                return [
                    Spelled(fields: [parameter: blank, other: value], isConflict: isConflict),
                    Spelled(fields: [parameter: value, other: blank], isConflict: isConflict),
                ]
            }
            return blankPairs + [
                Spelled(fields: [parameter: value, other: value], isConflict: false),
                Spelled(fields: [parameter: value, other: otherValue], isConflict: true),
            ]
        }
        let withoutTheName = zip(others, others.dropFirst()).map { first, second in
            Spelled(fields: [first: value, second: otherValue], isConflict: true)
        }
        return withTheName + withoutTheName
    }

    /// The object of some fields, with the keys in sorted order.
    ///
    /// - Parameter fields: The fields.
    /// - Returns: The object.
    private static func object(_ fields: [String: GeneratedContent]) -> GeneratedContent {
        GeneratedContent(kind: .structure(properties: fields, orderedKeys: fields.keys.sorted()))
    }

    // MARK: - Code mode

    @Test("the table of code mode has each verb that has a parameter")
    func theTableHasEachVerb() throws {
        let expected = try Self.verbs().filter { !SharedArgumentAliasTests.parameters(of: $0.value).isEmpty }.keys

        #expect(!expected.isEmpty)
        #expect(Set(try Self.verbParameters().map(\.verb)) == Set(expected))
    }

    @Test("in code mode, one rule reads the spellings of each parameter", arguments: try verbParameters())
    func codeModeReadsTheSpellings(_ row: VerbParameter) throws {
        let tool = try #require(try Self.verbs()[row.verb])
        let value = GeneratedContent("given")
        let calls = Self.calls(
            of: row.parameter, others: row.others, acceptsEmptyText: row.acceptsEmptyText, value: value,
            otherValue: GeneratedContent("other"))
        for call in calls {
            let content = Self.object(call.fields)
            if call.isConflict {
                let conflict = ParameterConflict(parameter: row.parameter, keys: Array(call.fields.keys))
                #expect(
                    throws: ToolInvokerError(
                        kind: .conflictingParameter, field: row.parameter,
                        message: OperationError.conflictingParameter(conflict).description),
                    "call: \(content.jsonString)"
                ) {
                    try ToolInvoker.renamingArguments(content, for: tool)
                }
            } else {
                let renamed = try ToolInvoker.renamingArguments(content, for: tool)
                #expect(
                    renamed.jsonString == Self.object([row.parameter: value]).jsonString,
                    "call: \(content.jsonString)")
            }
        }
    }

    // MARK: - A direct call

    /// A value that no parameter type decodes, so that a call whose spellings
    /// the tool reads stops before its operation runs.
    private static let marker = GeneratedContent(properties: ["marker": 1])

    /// A second such value, different from ``marker``.
    private static let otherMarker = GeneratedContent(properties: ["marker": 2])

    @Test("the table of the direct calls has each operation that has a parameter")
    func theTableHasEachOperation() throws {
        let expected = try Self.operationTools().values.flatMap { tool in
            tool.modelOperationDescriptors.filter { !$0.parameters.isEmpty }.map { "\(tool.name) \($0.opString)" }
        }

        #expect(!expected.isEmpty)
        #expect(Set(try Self.operationParameters().map { "\($0.tool) \($0.opString)" }) == Set(expected))
    }

    @Test("in a direct call, one rule reads the spellings of each parameter", arguments: try operationParameters())
    func aDirectCallReadsTheSpellings(_ row: OperationParameter) async throws {
        let tool = try #require(try Self.operationTools()[row.tool])
        let calls = Self.calls(
            of: row.parameter, others: row.others, acceptsEmptyText: row.acceptsEmptyText, value: Self.marker,
            otherValue: Self.otherMarker)
        let required = Dictionary(uniqueKeysWithValues: row.otherRequired.map { ($0, Self.marker) })
        for call in calls {
            var fields = required.merging(call.fields) { _, given in given }
            fields[OperationKeys.opFieldName] = GeneratedContent(row.opString)
            let content = Self.object(fields)
            let conflict = ParameterConflict(parameter: row.parameter, keys: Array(call.fields.keys))
            let expected = call.isConflict ? OperationError.conflictingParameter(conflict) : .decodingFailed

            await #expect(throws: expected, "call: \(content.jsonString)") {
                try await tool.perform(content)
            }
        }
    }

    // MARK: - The marks and the aliases

    @Test("only the parameters whose empty text has a meaning are marked, in each operation tool")
    func theOperationToolsMarkTheEmptyTexts() throws {
        let marked = try Self.operationParameters().filter(\.acceptsEmptyText)
            .map { "\($0.tool) \($0.opString).\($0.parameter)" }

        #expect(Set(marked) == Self.emptyTextOperationParameters)
    }

    @Test("each marked parameter of code mode is a parameter of its verb")
    func eachMarkedVerbParameterExists() throws {
        let all = Set(try Self.verbParameters().map { "\($0.verb).\($0.parameter)" })

        #expect(Self.emptyTextVerbParameters.isSubset(of: all))
    }

    @Test("no verb has an alias of two of its parameters", arguments: try aliasedVerbPaths())
    func noAliasStandsForTwoParameters(_ path: String) throws {
        let tool = try #require(try Self.verbs()[path])
        let aliased = try #require(tool as? any NounAliasedTool)
        let renames = OperationResolver().argumentRenames(
            verb: aliased.aliasVerb, parameters: SharedArgumentAliasTests.parameters(of: tool).sorted(),
            declaredAliases: aliased.declaredArgumentAliases, in: aliased.aliasTable)

        #expect(renames.conflicts.isEmpty)
    }

    /// The reader moves a value to the name of the parameter that a key
    /// spells. The check of a secret value finds it by its key. So no
    /// spelling of a parameter is a name of a secret value.
    @Test("no spelling of a parameter of a verb is a name of a secret value", arguments: try verbParameters())
    func noSpellingIsASecretName(_ row: VerbParameter) {
        let secretNames = ([row.parameter] + row.others).filter(ModelSecretValueCheck.isSecretFieldName)

        #expect(secretNames.isEmpty)
    }
}
