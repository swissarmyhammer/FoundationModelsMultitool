// `WebTool` — the `web` operation tool: `search web` and `read web` (with the
// verbs `fetch` and `open` of the family of `read`), in the form of
// `SessionsTool` (the unified namespace of Extras docs/SHARED-SURFACES.md,
// part 2).
//
// The tool is BESIDE the web capability. It makes no new search and no new
// read: each operation calls the `search` verb or the `fetch` verb of
// `WebCapability` over one `WebContext`. The pages are the standard pages of
// Extras `ListPaging`: `limit` and `cursor` in place of `count`, `offset` and
// `maxCharacters`.
//
// No host mounts the tool yet, and `tools.web.search` and `tools.web.fetch`
// do not change. The operations state no `exposure:` until the Extras
// argument lands; then each one is `.tool` (no GraphQL group).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The `web` tool: find pages on the web, and read one page in parts.
///
/// The operations are ``operations``. Each answer is the JSON text of a page:
/// a ``WebSearchPage`` or a ``WebReadPage``. A bad argument, a refused
/// address and a failed request each give a page with a `correction`, never
/// a thrown error.
///
/// **The tool is a value type.** Each copy shares the one `WebContext` of the
/// tool: one session, one address guard and the page files of the session.
public struct WebTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The JSON text of a page, or a corrective text of the resolver.
    public typealias Output = String

    /// The description that the model reads.
    static let toolDescription = """
        Search the web and read web pages. search web gives a page of ranked hits; read web gives the content of one \
        page whose url you have, in parts. Each page of a search and each part of a page ends with nextCursor; give \
        it as cursor to get the next one.
        """

    /// The operations of the tool, in the order of the schema.
    static let operations: [AnyOperation<WebContext>] = [
        AnyOperation(SearchWeb.self),
        AnyOperation(ReadWeb.self),
    ]

    /// The tool that resolves and dispatches each call.
    let operationTool: OperationTool<WebContext>

    /// Makes the `web` tool over a new web context.
    ///
    /// The initializer sends no request.
    ///
    /// - Parameters:
    ///   - configuration: The search providers in the order to try, the fetch
    ///     policy, and the environment that the API keys come from. The
    ///     default, `.fromEnvironment()`, uses each keyed provider whose
    ///     variable is set, then the keyless providers.
    ///   - sessionConfiguration: The configuration of the one `URLSession` of
    ///     the tool. The default is `.ephemeral`.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        configuration: WebConfiguration = .fromEnvironment(),
        sessionConfiguration: URLSessionConfiguration = .ephemeral
    ) throws {
        try self.init(
            context: WebContext(configuration: configuration, sessionConfiguration: sessionConfiguration))
    }

    /// Makes the `web` tool over a web context.
    ///
    /// - Parameter context: The web context that each operation uses. A test
    ///   gives a context over a stub session.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    init(context: WebContext) throws {
        operationTool = try OperationTool(
            name: WebNames.noun,
            description: Self.toolDescription,
            context: context,
            operations: Self.operations,
            resolver: OperationResolver(nouns: [WebNames.web]))
    }

    /// The model-facing name of the tool: `web`.
    public var name: String {
        operationTool.name
    }

    /// The description that the model reads.
    public var description: String {
        operationTool.description
    }

    /// The fused schema of the operations.
    public var parameters: GenerationSchema {
        operationTool.parameters
    }

    /// Whether FoundationModels puts ``parameters`` into the prompt. The same
    /// value as the operation tool.
    public var includesSchemaInInstructions: Bool {
        operationTool.includesSchemaInInstructions
    }

    /// One descriptor for each operation, in tool order. The registry of
    /// `runCode` mounts one verb for each.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// The descriptor of the operation that ``call(arguments:)`` runs for
    /// `arguments`: the answer of the operation tool, which reads the short
    /// form, the verb synonyms and the verb families.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        operationTool.operationDescriptor(for: arguments)
    }

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The JSON text of the page, or a corrective text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.call(arguments: arguments))
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields of
    ///   one operation.
    /// - Returns: The JSON text of the page, or a corrective text.
    /// - Throws: The refusal of `OperationTool.perform(_:)` for a payload
    ///   that names no operation or lacks a required field.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.perform(arguments))
    }
}

extension PageError {
    /// The text of the error in the `correction` of a page of the `web` tool:
    /// the code, then the message.
    var correctionText: String {
        "\(code): \(message)"
    }
}
