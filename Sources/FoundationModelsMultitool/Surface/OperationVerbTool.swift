// `OperationVerbTool` — one operation of an `OperationDescribing` tool,
// presented as an ordinary `FoundationModels.Tool`.
//
// An `OperationDescribing` tool (`FoundationModelsExtras`) dispatches many
// operations through one `call(arguments:)` whose payload carries an `op` key.
// The grammar of this package wants one verb for each operation
// (`tools.notes.addNote`), with a schema of that operation alone, so this type
// wraps one `OperationDescriptor` of the parent and stands in for the verb. It
// is the unit the registry mounts, `ToolInvoker` validates, and `searchTools`
// indexes.
//
// It follows `Capabilities/MCP/MCPTool.swift`: one Swift type,
// `Arguments = GeneratedContent`, and a schema given at run time. Two things
// differ. The schema is built here, from the descriptor, with
// `DynamicGenerationSchema`; and the surface the model reads is rendered from
// the descriptor through the typed path of `ToolAPIRenderer`, so the order of
// the parameters and their choices come from the descriptor and not from how
// the schema encodes.
//
// It is a `SingleOperationTool` of Extras: a rule gate, the witness of an
// inner call and `OperationLookup` read its one operation for a call, which
// names no `op`. It is not `OperationDescribing`: the registry expands each
// `OperationDescribing` tool into its verbs, and a verb is not such a tool.
//
// **The type is internal**, the way `MCPTool` is: the capability that
// registers the verbs of an `OperationDescribing` tool is the production
// caller, and the tests reach the type with `@testable import`.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The `FoundationModels.Tool` that presents one operation of an
/// `OperationDescribing` tool as a verb of its own.
///
/// One `OperationVerbTool` stands for exactly one ``descriptor`` of one
/// ``parent``. Its ``parameters`` schema holds the parameters of that
/// operation and no `op` key. ``call(arguments:)`` adds the `op` key itself and
/// hands the payload to `parent.perform(_:)`, so the parent checks the payload
/// at dispatch as it does for a model call.
struct OperationVerbTool: Tool, Sendable {
    /// `GeneratedContent` already conforms to `ConvertibleFromGeneratedContent`
    /// (the identity conversion), so no per-verb `Generable` type is needed.
    typealias Arguments = GeneratedContent

    /// The parsed answer of the parent: an object or an array when the parent
    /// answered JSON text, and a string otherwise.
    typealias Output = GeneratedContent

    /// The key of the op string in a payload of ``parent``.
    static let opKey = "op"

    /// The characters that separate the words of an op string.
    private static let wordSeparators: Set<Character> = [" ", "_", "-"]

    /// The tool every call goes to.
    let parent: any OperationDescribing

    /// The one operation of ``parent`` this verb presents. Only
    /// ``calledByADeleteName`` changes it, and only its facts.
    private(set) var descriptor: OperationDescriptor

    /// The model name of ``descriptor`` in ``parent``, as a `runCode` snippet
    /// calls it — see ``modelName(of:in:)``.
    let name: String

    /// The schema of the parameters of ``descriptor``, with no `op` property.
    ///
    /// It serves `ToolInvoker.validate` and the `Tool` conformance only; the
    /// rendered surface comes from ``render()``.
    let parameters: GenerationSchema

    /// Always `true`: the schema of this one operation is the one the model needs.
    let includesSchemaInInstructions = true

    /// The description of ``descriptor``.
    var description: String { descriptor.description }

    /// Creates the verb for one operation of `parent`.
    ///
    /// This init builds the short-name table of `parent` for each call
    /// (``modelName(of:in:)``). The registry builds the table one time for
    /// each tool and gives the name to ``init(parent:descriptor:name:)``.
    /// A direct call of the `sessions` tool with a check makes one verb at a
    /// time with this init (`SessionsTool.checkingContentReads(with:)`).
    ///
    /// - Parameters:
    ///   - parent: The tool every call goes to.
    ///   - descriptor: The operation of `parent` this verb presents.
    /// - Throws: What `GenerationSchema.init(root:dependencies:)` throws when
    ///   the parameters of `descriptor` do not make a valid schema.
    init(parent: any OperationDescribing, descriptor: OperationDescriptor) throws {
        try self.init(parent: parent, descriptor: descriptor, name: Self.modelName(of: descriptor, in: parent).snippet)
    }

    /// Creates the verb for one operation of `parent`, with a model name that
    /// the caller found.
    ///
    /// `MultiTool.RegistrySource.verbs(of:)` uses this init: it builds the
    /// short-name table of `parent` one time for all the verbs of `parent`,
    /// and does not build it again for each verb.
    ///
    /// - Parameters:
    ///   - parent: The tool every call goes to.
    ///   - descriptor: The operation of `parent` this verb presents.
    ///   - name: The model name of `descriptor` in `parent`, as
    ///     ``modelName(of:in:)`` gives its snippet.
    /// - Throws: What `GenerationSchema.init(root:dependencies:)` throws when
    ///   the parameters of `descriptor` do not make a valid schema.
    init(parent: any OperationDescribing, descriptor: OperationDescriptor, name: String) throws {
        self.parent = parent
        self.descriptor = descriptor
        self.name = name
        self.parameters = try Self.schema(for: descriptor, named: name)
    }

    /// This verb as a call by a name that says delete runs it, with the fact
    /// `delete` (`OperationDescriptor.calledByADeleteName`), or `nil` when
    /// such a call has the facts of the verb. It runs the same operation.
    var calledByADeleteName: OperationVerbTool? {
        descriptor.calledByADeleteName.map { marked in
            var verb = self
            verb.descriptor = marked
            return verb
        }
    }

    // MARK: - The verb name

    /// The model name of one operation in its tool: the `op` choice of the
    /// tool and the name of the verb in `tools.<noun>`.
    ///
    /// The names come from `ModelOperationName.of(descriptors:inTool:)` of
    /// Extras over the model view of `parent`
    /// (`modelOperationDescriptors`), the same view that gives the `op`
    /// choices of the tool. Thus `search sessions` in the tool `sessions` is
    /// `search`, `read inbox` stays `readInbox`, and two operations with one
    /// short name each keep the long form. A descriptor that is not in the
    /// model view gets `OperationDescriptor.modelName(inTool:)`, which checks
    /// no other operation.
    ///
    /// This function reads the model view of `parent` and builds its
    /// short-name table for each call. `MultiTool.RegistrySource.verbs(of:)`
    /// builds the table one time for each tool with ``modelNames(of:in:)``,
    /// and gives each name to ``init(parent:descriptor:name:)``. The only
    /// caller in the sources is ``init(parent:descriptor:)``.
    ///
    /// - Parameters:
    ///   - descriptor: The operation.
    ///   - parent: The tool of the operation, whose name is the noun of the tool.
    /// - Returns: The model name, for example `search` and `readInbox`.
    static func modelName(
        of descriptor: OperationDescriptor, in parent: any OperationDescribing
    ) -> ModelOperationName {
        let names = modelNames(of: parent.modelOperationDescriptors, in: parent)
        return modelName(of: descriptor, in: parent, names: names)
    }

    /// The short-name table of `parent`: the model name of each operation of
    /// `view`, by its op string.
    ///
    /// The names come from `ModelOperationName.of(descriptors:inTool:)` of
    /// Extras over all of `view`. When two operations have one op string, the
    /// first in `view` gives the name.
    ///
    /// - Parameters:
    ///   - view: The model view of `parent` (`modelOperationDescriptors`).
    ///   - parent: The tool, whose name is the noun of the tool.
    /// - Returns: The model names, by op string.
    static func modelNames(
        of view: [OperationDescriptor], in parent: any OperationDescribing
    ) -> [String: ModelOperationName] {
        let names = ModelOperationName.of(descriptors: view, inTool: parent.name)
        return Dictionary(zip(view.map(\.opString), names)) { first, _ in first }
    }

    /// The model name of one operation, from the short-name table of its
    /// tool.
    ///
    /// A descriptor that is not in the table gets
    /// `OperationDescriptor.modelName(inTool:)`, which checks no other
    /// operation.
    ///
    /// - Parameters:
    ///   - descriptor: The operation.
    ///   - parent: The tool of the operation, whose name is the noun of the tool.
    ///   - names: The short-name table of `parent`, from ``modelNames(of:in:)``.
    /// - Returns: The model name.
    static func modelName(
        of descriptor: OperationDescriptor, in parent: any OperationDescribing,
        names: [String: ModelOperationName]
    ) -> ModelOperationName {
        names[descriptor.opString] ?? descriptor.modelName(inTool: parent.name)
    }

    /// The camelCase identifier of an op string.
    ///
    /// The op string is split on spaces, underscores and hyphens, and every
    /// word is lowercased. The first word stays lowercase; each other word
    /// gets a capital first letter. So `get symbol` gives `getSymbol`,
    /// `get type_definition` gives `getTypeDefinition`, and the case of the
    /// input does not reach the identifier: `GET Type_Definition` gives
    /// `getTypeDefinition` too.
    ///
    /// - Parameter opString: The op string of one operation.
    /// - Returns: The identifier, or an empty string for an op string with no word.
    static func verbName(for opString: String) -> String {
        let words = opString.split(whereSeparator: wordSeparators.contains).map { $0.lowercased() }
        guard let first = words.first else { return "" }
        let rest = words.dropFirst().map { word in word.prefix(1).uppercased() + word.dropFirst() }
        return ([first] + rest).joined()
    }

    // MARK: - The schema

    /// The `GenerationSchema` of the parameters of `descriptor`.
    ///
    /// - Parameters:
    ///   - descriptor: The operation.
    ///   - name: The verb name, which names the root schema.
    /// - Returns: The schema.
    /// - Throws: What `GenerationSchema.init(root:dependencies:)` throws.
    private static func schema(for descriptor: OperationDescriptor, named name: String) throws -> GenerationSchema {
        let properties = descriptor.parameters.map { parameter in
            DynamicGenerationSchema.Property(
                name: parameter.name,
                description: parameter.description,
                schema: dynamicSchema(for: parameter, verbName: name),
                isOptional: !parameter.required)
        }
        let root = DynamicGenerationSchema(name: name, description: descriptor.description, properties: properties)
        return try GenerationSchema(root: root, dependencies: [])
    }

    /// The dynamic schema of one parameter: the `anyOf` of its allowed values
    /// when it has some, else the schema of its type.
    ///
    /// - Parameters:
    ///   - parameter: The parameter.
    ///   - verbName: The verb name, which prefixes the name of a choice schema.
    /// - Returns: The dynamic schema.
    private static func dynamicSchema(
        for parameter: OperationParameterDescriptor, verbName: String
    ) -> DynamicGenerationSchema {
        guard let allowedValues = parameter.allowedValues else {
            return dynamicSchema(for: parameter.type, named: "\(verbName).\(parameter.name)")
        }
        return DynamicGenerationSchema(
            name: "\(verbName).\(parameter.name)", description: parameter.description, anyOf: allowedValues)
    }

    /// The dynamic schema of one parameter type.
    ///
    /// An `.object` is the `anyOf` of a string and an empty object, as the
    /// fused schema of Extras gives it: that schema has no `type`, so
    /// `ToolInvoker` takes both an object and JSON text for it (kanban24
    /// django__django-14997 seq 23396).
    ///
    /// - Parameters:
    ///   - type: The parameter type.
    ///   - name: The name of the parameter schema, unique in the verb, which
    ///     names the `anyOf` of an `.object`.
    /// - Returns: The dynamic schema.
    private static func dynamicSchema(for type: OperationParameterType, named name: String) -> DynamicGenerationSchema {
        switch type {
        case .string:
            DynamicGenerationSchema(type: String.self)
        case .integer:
            DynamicGenerationSchema(type: Int.self)
        case .number:
            DynamicGenerationSchema(type: Double.self)
        case .boolean:
            DynamicGenerationSchema(type: Bool.self)
        case .object:
            DynamicGenerationSchema(
                name: name, description: "one JSON object, or its text",
                anyOf: [
                    DynamicGenerationSchema(type: String.self),
                    DynamicGenerationSchema(name: "\(name).members", properties: []),
                ])
        case .array(let element):
            DynamicGenerationSchema(arrayOf: dynamicSchema(for: element, named: "\(name).element"))
        }
    }

    // MARK: - The rendered surface

    /// Renders the surface of this verb from ``descriptor``.
    ///
    /// The parameters render in descriptor order. Allowed values become
    /// `.string(choices:)`, and an array type becomes `.array(element:)`. The
    /// result is declared as a parsed JSON value, because ``call(arguments:)``
    /// parses JSON text before the snippet sees it.
    ///
    /// - Returns: The rendered descriptor.
    /// - Throws: `ToolAPIRendererError` when ``name`` is not a legal identifier.
    func render() throws -> ToolDescriptor {
        let arguments = descriptor.parameters.map { parameter in
            ToolAPIRenderer.RenderedParameter(
                name: parameter.name,
                shape: Self.shape(for: parameter),
                isRequired: parameter.required,
                description: parameter.description)
        }
        return try ToolAPIRenderer.render(name: name, description: description, arguments: arguments, returns: .json)
    }

    /// The rendered shape of one parameter: a string with choices when it has
    /// allowed values, else the shape of its type.
    ///
    /// - Parameter parameter: The parameter.
    /// - Returns: The shape.
    private static func shape(for parameter: OperationParameterDescriptor) -> ToolValueShape {
        guard let allowedValues = parameter.allowedValues else {
            return shape(for: parameter.type)
        }
        return .string(choices: allowedValues.map(InterpreterValue.string))
    }

    /// The rendered shape of one parameter type.
    ///
    /// - Parameter type: The parameter type.
    /// - Returns: The shape.
    private static func shape(for type: OperationParameterType) -> ToolValueShape {
        switch type {
        case .string:
            .string(choices: [])
        case .integer, .number:
            .number
        case .boolean:
            .boolean
        case .object:
            .any
        case .array(let element):
            .array(element: shape(for: element))
        }
    }

    // MARK: - The call

    /// Sends `arguments` with the op of ``descriptor`` to ``parent`` and parses
    /// the answer.
    ///
    /// The `op` key of this verb wins over any `op` the caller sent. Text the
    /// parent answers is parsed as JSON when `JSONSerialization` accepts it as
    /// an object or an array, so the snippet gets a parsed value; any other
    /// text reaches the snippet as a string.
    ///
    /// - Parameter arguments: The generated arguments of this one operation.
    /// - Returns: The parsed answer of the parent.
    /// - Throws: What `parent.perform(_:)` throws, unchanged, or what
    ///   `GeneratedContent.init(json:)` throws for JSON text it cannot read.
    func call(arguments: GeneratedContent) async throws -> GeneratedContent {
        let answer = try await parent.perform(Self.payload(from: arguments, op: descriptor.opString))
        return try Self.output(from: answer)
    }

    /// `arguments` with the `op` key set to `op`.
    ///
    /// The `op` key goes first in key order. An `arguments` value that is not
    /// an object carries no named fields, so the payload holds the `op` alone.
    ///
    /// - Parameters:
    ///   - arguments: The generated arguments.
    ///   - op: The op string of the operation.
    /// - Returns: The payload for `perform(_:)`.
    private static func payload(from arguments: GeneratedContent, op: String) -> GeneratedContent {
        let opContent = GeneratedContent(kind: .string(op))
        guard case .structure(var properties, let orderedKeys) = arguments.kind else {
            return GeneratedContent(kind: .structure(properties: [opKey: opContent], orderedKeys: [opKey]))
        }
        properties[opKey] = opContent
        let keys = [opKey] + orderedKeys.filter { $0 != opKey }
        return GeneratedContent(kind: .structure(properties: properties, orderedKeys: keys))
    }

    /// The generated content of the text a parent answered.
    ///
    /// - Parameter text: The answer of `perform(_:)`.
    /// - Returns: The parsed object or array when `text` is JSON, else the string.
    /// - Throws: What `GeneratedContent.init(json:)` throws.
    private static func output(from text: String) throws -> GeneratedContent {
        guard isJSONContainer(text) else {
            return GeneratedContent(text)
        }
        return try GeneratedContent(json: text)
    }

    /// Whether `JSONSerialization` reads `text` as a JSON object or array.
    ///
    /// - Parameter text: The text to check.
    /// - Returns: `true` for a JSON object or array.
    private static func isJSONContainer(_ text: String) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil
    }
}

// MARK: - The one operation

extension OperationVerbTool: SingleOperationTool {
    /// The one operation of the verb: ``descriptor``. Each call runs it.
    var operation: OperationDescriptor { descriptor }
}

// MARK: - The aliases of the arguments

extension OperationVerbTool: NounAliasedTool {
    /// The alias table of the noun of the operation, from the parent
    /// (``AliasTableOwning``), or a table with no alias when the parent gives
    /// none: the table of the one noun whose names have the words of the noun
    /// of the operation, in either number.
    var aliasTable: NounAliasTable {
        let tables = (parent as? any AliasTableOwning)?.aliasTables ?? []
        let table = tables.first { table in
            table.allNouns.contains { NameMatcher.hasSameWordsInEitherNumber($0, as: descriptor.noun) }
        }
        return table ?? NounAliasTable(singular: descriptor.noun, plural: descriptor.noun)
    }

    /// The canonical verb of the operation.
    var aliasVerb: String {
        descriptor.verb
    }

    /// The aliases that the operation declares on its parameters
    /// (`@OperationParam(aliases:)`).
    var declaredArgumentAliases: [String: [String]] {
        Dictionary(descriptor.parameters.map { ($0.name, $0.aliases) }) { first, _ in first }
    }

    /// The parameters that the operation marks
    /// (`@OperationParam(acceptsEmptyText:)`).
    var parametersThatAcceptEmptyText: Set<String> {
        Set(descriptor.parameters.filter(\.acceptsEmptyText).map(\.name))
    }
}
