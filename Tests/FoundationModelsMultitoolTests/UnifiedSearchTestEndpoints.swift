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

/// What a test search package does besides its rows.
struct UnifiedSearchThingOptions: Sendable {
    /// The filter keys that no item has.
    var unknownKeys: [String] = []

    /// `true` when the search fails with ``UnifiedSearchThingFailure``.
    var fails = false

    /// The text of a warning that each search adds to the response, or `nil` for none.
    var warning: String?

    /// `true` when each search of a model notes a change for the person, so that a case sees the path of the notice.
    var notesAChange = false

    /// The transaction of each call of the package in `extensions.txn`, or `nil` for none.
    var transaction: String?

    /// `true` when the search field of the package can be null.
    var nullable = false

    /// The scope of the group.
    var scope = GraphQLEndpointScope.server

    /// The marks of the package.
    var fieldMarks = GraphQLFieldMarks.none
}

/// The resolver of a test search package: one row for each title, in the order of the titles, page by page.
struct UnifiedSearchThingResolver: Sendable {
    /// The code of the warning of a package with a warning.
    static let warningCode = "SEARCH_WARNING"

    /// The singular noun of the rows, for example `apple`.
    let noun: String

    /// The title of each item, in the order of the search.
    let titles: [String]

    /// What the package does besides its rows.
    let options: UnifiedSearchThingOptions

    /// Resolves the search field: the rows after the cursor, up to `first`. The cursor is the index of the next row.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The arguments of the field.
    /// - Returns: The page.
    /// - Throws: ``UnifiedSearchThingFailure`` when the options say that the search fails.
    func search(
        context: CompositionContext, arguments: UnifiedSearchThingArguments
    ) async throws -> SearchRowPage<UnifiedSearchThing> {
        guard !options.fails else {
            throw UnifiedSearchThingFailure()
        }
        if let warning = options.warning {
            await context.warnings.add(warning, code: Self.warningCode)
        }
        if options.notesAChange, let title = titles.first {
            ResolverNotices.noteModelChange(
                viewer: context.viewer,
                PersonNotice(noun: noun, itemID: "\(noun)-0", itemName: title, kind: .movedToTrash))
        }
        let start = arguments.after.flatMap { Int($0) } ?? 0
        let end = min(titles.count, start + (arguments.first ?? ListPaging.defaultSize))
        let indexes = Array(start..<max(start, end))
        let page = Page(
            items: indexes.map { index in UnifiedSearchThing(id: "\(noun)-\(index)", title: titles[index]) },
            nextCursor: end < titles.count ? String(end) : nil, cursors: indexes.map { index in String(index + 1) },
            unknownKeys: options.unknownKeys, total: titles.count)
        return SearchRowPage(page: page) { thing in SearchRow(id: ToolkitID(thing.id), noun: noun, title: thing.title) }
    }

    /// Resolves the search field of a package whose search field can be null: the page of
    /// ``search(context:arguments:)``.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The arguments of the field.
    /// - Returns: The page.
    /// - Throws: ``UnifiedSearchThingFailure`` when the options say that the search fails: then the field is null.
    func nullableSearch(
        context: CompositionContext, arguments: UnifiedSearchThingArguments
    ) async throws -> SearchRowPage<UnifiedSearchThing>? {
        try await search(context: context, arguments: arguments)
    }
}

/// The Graphiti engine of a test search package.
struct UnifiedSearchThingAPI: API {
    /// The name of the search field of the package.
    static let searchField = "searchThings"

    /// The schema whose search field cannot be null, built once.
    static let builtSchema = Result { try makeSchema(nullable: false) }

    /// The schema whose search field can be null, built once.
    static let builtNullableSchema = Result { try makeSchema(nullable: true) }

    /// The root resolver.
    let resolver: UnifiedSearchThingResolver

    /// The schema.
    let schema: Schema<UnifiedSearchThingResolver, CompositionContext>

    /// Builds the schema of the package.
    ///
    /// - Parameter nullable: `true` for a search field that can be null.
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema(nullable: Bool) throws -> Schema<UnifiedSearchThingResolver, CompositionContext> {
        let builder = SchemaBuilder(UnifiedSearchThingResolver.self, CompositionContext.self)
            .addToolkitIDScalar()
            .addUnifiedSearchTypes()
            .add {
                Type(UnifiedSearchThing.self, as: "Thing") {
                    Field("id", at: \.id)
                }
                GraphQLPage.searchObjectType(of: UnifiedSearchThing.self, itemType: "Thing")
            }
        if nullable {
            builder.addQuery {
                Field(searchField, at: UnifiedSearchThingResolver.nullableSearch) {
                    Argument("query", at: \.query)
                    Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                    Argument(GraphQLPage.afterArgument, at: \.after)
                }
            }
        } else {
            builder.addQuery {
                Field(searchField, at: UnifiedSearchThingResolver.search) {
                    Argument("query", at: \.query)
                    Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                    Argument(GraphQLPage.afterArgument, at: \.after)
                }
            }
        }
        return try builder.build()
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
    ///   - options: What the package does besides its rows. The default does nothing more.
    /// - Returns: The group.
    /// - Throws: An error of the schema builder of the package.
    static func group(
        _ name: String, noun: String, titles: [String], probe: CompositionProbe,
        options: UnifiedSearchThingOptions = UnifiedSearchThingOptions()
    ) throws -> GraphQLCatalogGroup {
        let built = options.nullable ? UnifiedSearchThingAPI.builtNullableSchema : UnifiedSearchThingAPI.builtSchema
        let endpoint = CompositionEndpoint(
            name: name,
            engine: UnifiedSearchThingAPI(
                resolver: UnifiedSearchThingResolver(noun: noun, titles: titles, options: options),
                schema: try built.get()),
            probe: probe, transaction: options.transaction, fieldMarks: options.fieldMarks)
        return GraphQLCatalogGroup(
            name: name, noun: NounAliasTable(singular: noun, plural: name), scope: options.scope,
            sdl: endpoint.schema,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.search: UnifiedSearchThingAPI.searchField]),
            feeds: [:], fieldMarks: options.fieldMarks,
            descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: name), endpoint: { _ in endpoint })
    }

    /// A search group over a stub endpoint that runs no document, from the SDL of a search field: the shared types
    /// of the unified search, the type `Thing`, its search page, and the root field of the text.
    ///
    /// - Parameters:
    ///   - name: The name of the group.
    ///   - noun: The singular noun of the group.
    ///   - searchField: The SDL of the search field of the root `Query`, for example
    ///     `searchThings(query: String!): ThingSearchPage!`.
    ///   - pageDefinition: The SDL of the search page type. The default is the search page of Extras.
    ///   - sharedTypes: The SDL of the shared types of the unified search. The default is the SDL of Extras.
    /// - Returns: The group.
    static func staticGroup(
        _ name: String, noun: String, searchField: String,
        pageDefinition: String = GraphQLPage.searchTypeDefinition(itemType: "Thing"),
        sharedTypes: String = GraphQLUnifiedSearch.typeDefinitions()
    ) -> GraphQLCatalogGroup {
        let sdl = [
            sharedTypes, "type Thing { id: String! }", pageDefinition,
            "type Query { \(searchField) }",
        ].joined(separator: "\n")
        let endpoint = ComposedGraphQLSchemaFixtures.StubEndpoint(name: name, version: "1", scope: .server)
        return GraphQLCatalogGroup(
            name: name, noun: NounAliasTable(singular: noun, plural: name), scope: .server, sdl: sdl,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.search: UnifiedSearchThingAPI.searchField]),
            feeds: [:], fieldMarks: .none, descriptions: ComposedGraphQLSchemaFixtures.descriptions(of: name),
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

    /// The marks of the `apples` package of the cases where only a person can select its search field.
    static let applesPersonOnlyMarks = GraphQLFieldMarks([
        "Query.\(UnifiedSearchThingAPI.searchField)": GraphQLFieldMark(
            operations: [searchApples], parentOnly: false, personOnly: true)
    ])
}
