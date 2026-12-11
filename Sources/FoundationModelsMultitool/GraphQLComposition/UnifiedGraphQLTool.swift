// The model tool `graphql` (M5 of the unified namespace; Extras
// SHARED-SURFACES, "The unified namespace", parts 2, 7 and 8; the half of
// Multitool, section 6 and "The `graphql` tool for the model").
//
// The tool runs one document on the one endpoint `sah` of the session, with
// no viewer: a model tool call has no client. It runs in the task of the tool
// call, so a package resolver reads `ToolContext.current` with the session of
// the model. The gate of each call has the field checks of the host, the
// group set of the session, and the child-run test of the tool context.
//
// Its description is the map of the groups. It is generated from the
// `mapLine` of each group, and it is made again only when the registry
// changes (`MultiTool.RegistryBundle`), because each change of a description
// costs one prefill of the history of the session.

import FoundationModels
import FoundationModelsExtras
import GraphQL

/// The model tool `graphql`: one GraphQL document goes in, and one `{data, errors}` response comes out.
///
/// `MultiTool.Registry.makeSessionToolsAndStaging(selection:embedder:sample:)` mounts it after `searchTools` and
/// `runCode`, on the same `RegistryHolder`. Thus a registry that a refresher stages changes the groups of this tool,
/// its description, `tools.*` and the search at the same submission boundary.
///
/// Each call runs on the composed endpoint of the groups of the current registry (``ComposedGraphQLEndpoint``):
/// - with no viewer, so a field that only a person can select gives `PERSON_ONLY`;
/// - with the session of the tool context, which the endpoint resolver of each group gets;
/// - with the gate of the call: the field checks of the host (`MultiTool.Builder.withGraphQLFieldChecks(_:)`), the
///   groups of the session, and `isChildRun` when the session of the tool context has a parent session.
///
/// A subscription gives `SUBSCRIPTION_NOT_IN_TOOL`, and variables that are not a JSON object give
/// `INVALID_VARIABLES`, as for each GraphQL model tool (`GraphQLTool.answer`). Introspection runs as standard GraphQL.
public struct UnifiedGraphQLTool: Tool {
    /// The name of the tool: `graphql`.
    public let name = MultiTool.graphQLPath

    /// The schema of the arguments: `GraphQLArguments.generationSchema`.
    public var parameters: GenerationSchema {
        GraphQLArguments.generationSchema
    }

    /// The description of the tool for the model: the contract, the map line of each group of the session, and the
    /// introspection query of one group. The bundle of the registry makes it when the registry changes, never at a
    /// call.
    public var description: String {
        holder.current.graphQL.description
    }

    /// The box that holds the current registry bundle, which this tool shares with `runCode` and `searchTools`.
    private let holder: MultiTool.RegistryHolder

    /// The guard of each group of the current registry that touches files, by the name of the group.
    var fileGuards: [String: PathGuard] {
        holder.current.graphQL.fileGuards
    }

    /// The composed endpoint of the current registry, which the facts of a call of a snippet read
    /// (``GraphQLQueryFacts``), or `nil` when the registry has no group or its groups do not compose one schema.
    var composedEndpoint: ComposedGraphQLEndpoint? {
        try? holder.current.graphQL.endpoint.get()
    }

    /// The composed schema of the current registry, which a document of a call of a snippet runs against, or `nil`
    /// when the registry has no group or its groups do not compose one schema.
    var composedSchema: GraphQLSchema? {
        try? holder.current.graphQL.endpoint.get().composed.schema
    }

    /// Makes the tool over a holder.
    ///
    /// - Parameter holder: The box whose current bundle each call reads.
    init(holder: MultiTool.RegistryHolder) {
        self.holder = holder
    }

    /// Runs the document of the arguments on the composed endpoint of the session.
    ///
    /// A document or a variable value over a limit of the package gives `DOCUMENT_LIMIT` before any parse
    /// (``GraphQLDocumentLimits``): the check of a subscription below parses the document.
    ///
    /// - Parameter arguments: The decoded arguments of the call.
    /// - Returns: The GraphQL response (`{data, errors}`) as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example an error from the JSON encoder.
    public func call(arguments: GraphQLArguments) async throws -> String {
        if let limit = GraphQLDocumentLimits.refusal(query: arguments.query, variables: arguments.variables) {
            return try limit.responseJSON()
        }
        let surface = holder.current.graphQL
        return try await GraphQLTool.answer(arguments) { query, variables, operationName in
            try await surface.execute(query: query, variables: variables, operationName: operationName)
        }
    }
}

// MARK: - The generated map

extension UnifiedGraphQLTool {
    /// The text of the description when the session has no group.
    static let noGroupText =
        "This session has no group now, so no document can run. A group comes when a tool of the session gives one."

    /// The fixed contract of the tool: one document, the group form, the pages, and `tools.graphql`.
    static let contractText = """
        graphql runs one GraphQL document, a query or a mutation, on the one schema of this session, and gives \
        the response as JSON with data and errors. Each group is one field of the query type and of the mutation \
        type, so a document selects a group and then its fields: { <group> { <field>(<arguments>) { <fields> } } } \
        or mutation { <group> { <field>(<arguments>) { <fields> } } }. A list gives one page: send \
        \(GraphQLPage.firstArgument) for the size of the page, and send the \(GraphQLPage.nextCursorField) of a \
        page as \(GraphQLPage.afterArgument) to get the next page. A subscription does not run in this tool. Send \
        the values of the variables in variables, and the operation to run in operationName when the document has \
        more than one. A wrong name gives an error with the near names. In a runCode snippet, \
        tools.\(MultiTool.graphQLPath)(query, variables, operationName) gives the data of the response, and throws \
        the errors of a response with an error.
        """

    /// The text before the map lines of the groups.
    static let mapHeading = "The groups of this session:"

    /// The text before the introspection query of one group.
    static let introspectionHeading =
        "To read the fields and the arguments of one group, send this query with the type of that group, for example:"

    /// Gives the description of the tool for the groups of a session: the contract, the map line of each group in
    /// group order, and the introspection query of the first group.
    ///
    /// - Parameter groups: The groups of the session, in group order.
    /// - Returns: The description.
    static func description(of groups: [GraphQLCatalogGroup]) -> String {
        guard let first = groups.first else {
            return [contractText, noGroupText].joined(separator: "\n\n")
        }
        return [
            contractText,
            ([mapHeading] + groups.map(\.mapLine)).joined(separator: "\n"),
            [introspectionHeading, introspectionQuery(of: first)].joined(separator: "\n"),
        ].joined(separator: "\n\n")
    }

    /// Gives the introspection query that reads the query fields of one group, with their descriptions and their
    /// arguments.
    ///
    /// - Parameter group: The group.
    /// - Returns: The query, for example `{ __type(name: "SkillsQuery") { fields { … } } }`.
    public static func introspectionQuery(of group: GraphQLCatalogGroup) -> String {
        "{ __type(name: \"\(group.queryTypeName)\") "
            + "{ fields { name description args { name type { name kind ofType { name } } } } } }"
    }
}

// MARK: - The refusals

/// A refusal of a call of the model tool `graphql` before any group runs, because the session has no schema to run
/// the document on.
public enum UnifiedGraphQLRefusal: CodedError, Equatable {
    /// The code of ``noGroup``.
    public static let noGroupCode = "NO_GROUP"

    /// The code of ``compositionFailed(_:)``.
    public static let compositionFailedCode = "GRAPHQL_COMPOSITION_FAILED"

    /// The session has no group, so the schema has no field.
    case noGroup

    /// The groups of the session do not compose one schema. The host must correct the groups.
    case compositionFailed(GraphQLCompositionError)

    /// The code of the refusal.
    public var code: String {
        switch self {
        case .noGroup: Self.noGroupCode
        case .compositionFailed: Self.compositionFailedCode
        }
    }

    /// What is wrong, and what the caller can do.
    public var message: String {
        switch self {
        case .noGroup:
            UnifiedGraphQLTool.noGroupText + " Use the other tools of the session."
        case .compositionFailed(let error):
            "The groups of this session do not make one schema: \(error.description) No document can run until "
                + "the host corrects the groups. Use the other tools of the session."
        }
    }
}
