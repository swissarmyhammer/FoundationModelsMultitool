// The parts of a composed schema that the groups decide, and the cache that builds them one time (M3 of the unified
// namespace).

import FoundationModelsExtras
import GraphQL

/// The fields of a catalog group that decide its composed schema: each stored field of the group but its endpoint
/// resolver, which the composition never reads for the schema. Two groups with an equal fingerprint compose the same
/// schema.
struct ComposedGroupInputs: Hashable, Sendable {
    /// The name of the group.
    let name: String

    /// The owner of the group.
    let owner: String

    /// The noun table of the group.
    let noun: NounAliasTable?

    /// The scope of the group.
    let scope: GraphQLEndpointScope

    /// The form of the group.
    let form: GraphQLCatalogGroup.Form

    /// Whether the group has changes.
    let hasChanges: Bool

    /// The static SDL of the group.
    let sdl: String

    /// The standard fields of the group.
    let standardFields: GraphQLCatalogGroup.Fields

    /// The extra fields of the group.
    let extraFields: GraphQLCatalogGroup.Fields

    /// The declared extra fields of the group.
    let declaredExtraFields: [GraphQLCatalogGroup.ExtraField]

    /// The name hints of the group.
    let nameHints: [String: String]

    /// The feeds of the group.
    let feeds: [String: String]

    /// The texts of the group.
    let descriptions: GraphQLCatalogGroup.Descriptions

    /// The counted filters of the group.
    let countedFilters: [String]

    /// Reads the fingerprint of a group.
    ///
    /// - Parameter group: The group.
    init(of group: GraphQLCatalogGroup) {
        name = group.name
        owner = group.owner
        noun = group.noun
        scope = group.scope
        form = group.form
        hasChanges = group.hasChanges
        sdl = group.sdl
        standardFields = group.standardFields
        extraFields = group.extraFields
        declaredExtraFields = group.declaredExtraFields
        nameHints = group.nameHints
        feeds = group.feeds
        descriptions = group.descriptions
        countedFilters = group.countedFilters
    }
}

/// What the static SDL of some groups decide about their composed schema, and no session, no group object and no
/// endpoint resolver: the schema, the unified search, and the name of the root type of each group package.
///
/// A composed schema shares them with each other composed schema of equal groups. The resolvers of the schema read
/// the groups of a run from its context (``GroupRunContext/owner``), so the schema holds no group.
///
/// The GraphQL schema is immutable after the composition, and the GraphQL library reads it from any thread.
struct ComposedSchemaParts: @unchecked Sendable {
    /// The composed schema.
    let schema: GraphQLSchema

    /// The composed schema in SDL.
    let sdl: String

    /// The search groups of the root field `search`, and the fields of a row.
    let unifiedSearch: UnifiedSearchCatalog

    /// The name of the root type of the package of each group, by the root type, then by the name of the group.
    let packageRootTypeNames: [OperationType: [String: String]]

    /// The cache of the parts of the process: the parts of each group set are built one time.
    static let sharedCache = ComposedSchemaPartsCache()

    /// Composes the schema of some groups.
    ///
    /// - Parameters:
    ///   - sortedGroups: The groups, in the order of their names, with no group name twice and no reserved name.
    ///   - packageCache: The cache of the built static SDL of the groups.
    /// - Throws: Each refusal of ``ComposedGraphQLSchema/init(groups:)`` that the SDL of the groups decides.
    init(sortedGroups: [GraphQLCatalogGroup], packageCache: GroupPackageSchemaCache) throws(GraphQLCompositionError) {
        let packages = try sortedGroups.map { group throws(GraphQLCompositionError) in
            try GroupPackageSchema(group: group, cache: packageCache)
        }
        let reservedNames = Dictionary(
            sortedGroups.flatMap { group in [(group.queryTypeName, group.name), (group.mutationTypeName, group.name)] }
        ) { first, _ in first }
        let rootNames = Set(OperationType.allCases.map(\.conventionalRootTypeName))
        var merge = try GroupTypeMerge(packages: packages, reservedNames: reservedNames, rootNames: rootNames)
        let searchTypes = try ComposedUnifiedSearch.typeDefinitions()
        try merge.add(
            shared: searchTypes + ComposedUnifiedSearch.rootTypeDefinitions(of: searchTypes),
            for: ComposedUnifiedSearch.fieldName)
        let text = try ComposedGraphQLSDL(packages: packages, merge: merge).text
        let built: GraphQLSchema
        do {
            built = try buildSchema(source: text)
            try ComposedGraphQLResolvers.install(on: built, groupNames: Set(sortedGroups.map(\.name)))
        } catch {
            throw .invalidComposedSchema(reason: GraphQLCompositionError.reason(of: error))
        }
        schema = built
        sdl = printSchema(schema: built)
        unifiedSearch = try UnifiedSearchCatalog(packages: packages, searchTypes: searchTypes)
        packageRootTypeNames = Dictionary(
            uniqueKeysWithValues: [OperationType.query, .mutation].map { operation in
                let names = packages.map { package in (package.group.name, package.rootTypeName(of: operation)) }
                return (operation, Dictionary(uniqueKeysWithValues: names))
            })
    }
}

/// The parts of the composed schema of each group set, by the fingerprints of the groups in the order of their names:
/// the result of the composition, or its refusal.
typealias ComposedSchemaPartsCache = OnceCache<[ComposedGroupInputs], Result<ComposedSchemaParts, GraphQLCompositionError>>
