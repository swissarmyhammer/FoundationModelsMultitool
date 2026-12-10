import FoundationModelsExtras
import Graphiti
import GraphQL

@testable import FoundationModelsMultitool

// The small Graphiti search packages of the cases of `ComposedUnifiedSearchTests`: each package has one standard
// search page with the rows of the unified search (`SearchRowPage`), over a fixed list of titles. No package of this
// module gives the rows that these cases need (each title, each total, each unknown key, each error), so each case
// uses the packages of this file.

/// An item of a test search package.
struct UnifiedSearchThing: Codable, Sendable {
    /// The id of the item.
    let id: String

    /// The title of the item, which only its row gives.
    let title: String
}

/// The arguments of the search field of a test search package.
struct UnifiedSearchThingArguments: Codable, Sendable {
    /// The query.
    let query: String

    /// The most rows of the page, or `nil` for the default of the field.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?
}

/// The error of a test search package whose search fails.
struct UnifiedSearchThingFailure: CodedError {
    /// The code of the error.
    static let failureCode = "SEARCH_FAILED"

    /// The code of the error: ``failureCode``.
    var code: String {
        Self.failureCode
    }

    /// The message of the error.
    var message: String {
        "The search failed."
    }
}

/// The resolver of a test search package: one row for each title, in the order of the titles, page by page.
struct UnifiedSearchThingResolver: Sendable {
    /// The singular noun of the rows, for example `apple`.
    let noun: String

    /// The title of each item, in the order of the search.
    let titles: [String]

    /// The filter keys that no item has.
    let unknownKeys: [String]

    /// `true` when the search fails with ``UnifiedSearchThingFailure``.
    let fails: Bool

    /// Resolves the search field: the rows after the cursor, up to `first`. The cursor is the index of the next row.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The arguments of the field.
    /// - Returns: The page.
    /// - Throws: ``UnifiedSearchThingFailure`` when ``fails`` is `true`.
    func search(
        context _: CompositionContext, arguments: UnifiedSearchThingArguments
    ) throws -> SearchRowPage<UnifiedSearchThing> {
        guard !fails else {
            throw UnifiedSearchThingFailure()
        }
        let start = arguments.after.flatMap { Int($0) } ?? 0
        let end = min(titles.count, start + (arguments.first ?? ListPaging.defaultSize))
        let indexes = Array(start..<max(start, end))
        let page = Page(
            items: indexes.map { index in UnifiedSearchThing(id: "\(noun)-\(index)", title: titles[index]) },
            nextCursor: end < titles.count ? String(end) : nil, cursors: indexes.map { index in String(index + 1) },
            unknownKeys: unknownKeys, total: titles.count)
        return SearchRowPage(page: page) { thing in SearchRow(id: ToolkitID(thing.id), noun: noun, title: thing.title) }
    }
}

/// The Graphiti engine of a test search package.
struct UnifiedSearchThingAPI: API {
    /// The name of the search field of the package.
    static let searchField = "searchThings"

    /// The schema, built once.
    static let builtSchema = Result { try makeSchema() }

    /// The root resolver.
    let resolver: UnifiedSearchThingResolver

    /// The schema.
    let schema: Schema<UnifiedSearchThingResolver, CompositionContext>

    /// Builds the schema of the package.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<UnifiedSearchThingResolver, CompositionContext> {
        try SchemaBuilder(UnifiedSearchThingResolver.self, CompositionContext.self)
            .addToolkitIDScalar()
            .addUnifiedSearchTypes()
            .add {
                Type(UnifiedSearchThing.self, as: "Thing") {
                    Field("id", at: \.id)
                }
                GraphQLPage.searchObjectType(of: UnifiedSearchThing.self, itemType: "Thing")
            }
            .addQuery {
                Field(searchField, at: UnifiedSearchThingResolver.search) {
                    Argument("query", at: \.query)
                    Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                    Argument(GraphQLPage.afterArgument, at: \.after)
                }
            }
            .build()
    }
}

/// The groups of the unified search cases, over the test search packages of one probe.
enum UnifiedSearchGroups {
    /// A search group over a test search package.
    ///
    /// - Parameters:
    ///   - name: The name of the group, the plural of the noun, for example `apples`.
    ///   - noun: The singular noun of the group, for example `apple`.
    ///   - titles: The title of each item, in the order of the search.
    ///   - probe: The probe of the case.
    ///   - unknownKeys: The filter keys that no item has. The default has none.
    ///   - fails: `true` when the search of the package fails. The default is `false`.
    ///   - scope: The scope of the group. The default is ``GraphQLEndpointScope/server``.
    ///   - fieldMarks: The marks of the package. The default has none.
    /// - Returns: The group.
    /// - Throws: An error of the schema builder of the package.
    static func group(
        _ name: String, noun: String, titles: [String], probe: CompositionProbe, unknownKeys: [String] = [],
        fails: Bool = false, scope: GraphQLEndpointScope = .server, fieldMarks: GraphQLFieldMarks = .none
    ) throws -> GraphQLCatalogGroup {
        let endpoint = CompositionEndpoint(
            name: name,
            engine: UnifiedSearchThingAPI(
                resolver: UnifiedSearchThingResolver(noun: noun, titles: titles, unknownKeys: unknownKeys, fails: fails),
                schema: try UnifiedSearchThingAPI.builtSchema.get()),
            probe: probe, transaction: nil, fieldMarks: fieldMarks)
        return GraphQLCatalogGroup(
            name: name, noun: NounAliasTable(singular: noun, plural: name), scope: scope, sdl: endpoint.schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.search: UnifiedSearchThingAPI.searchField]),
            feeds: [:], fieldMarks: fieldMarks, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: name),
            endpoint: { _ in endpoint })
    }

    /// The read operation `search apple` of the search field of the `apples` package, for the cases that give the
    /// field an operation, so that the gate runs its checks on it.
    static let searchApples = GraphQLFieldOperation(
        tool: "apples",
        descriptor: OperationDescriptor(
            verb: "search", noun: "apple", opString: "search apple", description: "Search the apples.",
            parameters: [], isReadOnly: true))

    /// The marks of the `apples` package of the cases where the gate checks its search field.
    static let applesMarks = GraphQLFieldMarks([
        "Query.\(UnifiedSearchThingAPI.searchField)": GraphQLFieldMark.query(operations: [searchApples])
    ])
}
