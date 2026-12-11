// The one GraphQL schema of the catalog groups (M3 of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", parts 4, 5 and 7; the half
// of Multitool, section 2).
//
// The composition reads the STATIC SDL of each group, so it runs with no
// session and no model: a host composes the schema with it, and the doctor
// of a host checks the groups with the same path. For the gate of each group,
// it also takes the schema that runs the documents of the package, from the
// endpoint of the group with no session, when that endpoint gives one.
//
// A run of a document delegates each group selection to the endpoint of its
// package (`ComposedGraphQLSchema+Run.swift`, `ComposedGraphQLSchema+Feeds.swift`).

import FoundationModelsExtras
import GraphQL

/// The one GraphQL schema of some catalog groups: a root `Query` and a root
/// `Mutation` with one field for each group (`notes: NotesQuery`), the group
/// types, the root `Subscription` with the feeds of the groups, and the merged
/// types of the packages.
///
/// The root field of a group can be null (the coordinator, 2026-12-08): when a
/// field of a package that is not null fails, only the key of that group is
/// null, with the errors of its package, and the data of each other group
/// stays. So a write of another group in the same mutation stays visible, and
/// a model does not send it again.
public struct ComposedGraphQLSchema: Sendable {
    /// The composed schema. Introspection runs on it.
    public let schema: GraphQLSchema

    /// The groups of the schema, in the order of their names, or no group after ``close()``.
    public var groups: [GraphQLCatalogGroup] {
        owner.groups
    }

    /// The schema of the package of each group, by the name of the group, which the gate checks each package document
    /// against. It is the schema that runs the documents of the package (``GraphQLEndpoint/executableSchema``) of the
    /// endpoint of the group with no session, else the one from the SDL of the group (``GroupPackageSchema``): the
    /// SDL does not hold each default of a schema that is built in Swift, so a gate on it refuses a field that leaves
    /// out an input of a custom scalar. The composition built or took each one, so the gate builds no schema for a
    /// call. A schema holds no group, so it stays after ``close()``.
    let gateSchemas: [String: GraphQLGateSchema]

    /// The schema from the SDL of the package of each group, by the name of the group, for the walk of a package
    /// document that proves the ids of its nested fields (``NestedFieldProof``).
    let packageSchemas: [String: GraphQLSchema]

    /// The search groups of the root field `search`, and the fields of a row (``ComposedUnifiedSearch``). They hold
    /// no group, so they stay after ``close()``.
    let unifiedSearch: UnifiedSearchCatalog

    /// The one owner of the groups and of the resolvers of their root fields. Each resolver on a type of ``schema``
    /// holds it weakly, so the release of the last copy of this schema releases each group.
    let owner: ComposedGraphQLOwner

    /// Composes the one schema from the static SDL of each group.
    ///
    /// Equal definitions of one type merge; their descriptions are not
    /// compared, and the description of the group that comes first by name
    /// stays. The composition calls the endpoint resolver of each group one
    /// time, with no session, for the schema of its gate.
    ///
    /// The root `Query` also has the field `search` of the unified search (``ComposedUnifiedSearch``), with the
    /// types of `GraphQLUnifiedSearch`, which merge with the same types of each package.
    ///
    /// - Parameter groups: The groups, in any order.
    /// - Throws: ``GraphQLCompositionError/duplicateGroup(name:)`` for two groups of one name,
    ///   ``GraphQLCompositionError/reservedRootFieldName(group:)`` for a group with the name of a root field that is
    ///   not a group field, for example `search`, ``GraphQLCompositionError/sharedTypeClash(type:group:rootField:)``
    ///   for a package type with the name of a shared type of the root field `search` and another definition,
    ///   ``GraphQLCompositionError/invalidGroupSchema(group:reason:)`` for a group SDL that does not build,
    ///   ``GraphQLCompositionError/duplicateGroupField(group:name:fields:)`` for a standard field and an extra field
    ///   of one name with two package root fields,
    ///   ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` for a group field or a feed with
    ///   no package root field, ``GraphQLCompositionError/typeClash(type:groups:)`` for two different definitions of
    ///   one type, and ``GraphQLCompositionError/invalidComposedSchema(reason:)`` when the composed SDL does not
    ///   build.
    public init(groups: [GraphQLCatalogGroup]) throws(GraphQLCompositionError) {
        try self.init(
            groups: groups,
            runningSchemas: Self.runningSchemas(of: groups.map { group in (group.name, group.endpoint(nil)) }))
    }

    /// Composes the one schema, as ``init(groups:)`` does, with the schemas that run the documents of the packages,
    /// which the caller took already.
    ///
    /// - Parameters:
    ///   - groups: The groups, in any order.
    ///   - runningSchemas: The schema that runs the documents of each package that gives one, by the name of its
    ///     group (``runningSchemas(of:)``).
    /// - Throws: Each refusal of ``init(groups:)``.
    init(
        groups: [GraphQLCatalogGroup], runningSchemas: [String: GraphQLSchema]
    ) throws(GraphQLCompositionError) {
        let sortedGroups = groups.sorted { first, second in first.name < second.name }
        if let duplicate = zip(sortedGroups, sortedGroups.dropFirst()).first(where: { $0.name == $1.name }) {
            throw .duplicateGroup(name: duplicate.0.name)
        }
        if let reserved = sortedGroups.first(where: { group in
            ComposedUnifiedSearch.reservedRootFieldNames.contains(group.name)
        }) {
            throw .reservedRootFieldName(group: reserved.name)
        }
        let packages = try sortedGroups.map { group throws(GraphQLCompositionError) in
            try GroupPackageSchema(group: group)
        }
        let reservedNames = Dictionary(
            sortedGroups.flatMap { group in [(group.queryTypeName, group.name), (group.mutationTypeName, group.name)] }
        ) { first, _ in first }
        let rootNames = Set(OperationType.allCases.map(\.conventionalRootTypeName))
        var merge = try GroupTypeMerge(packages: packages, reservedNames: reservedNames, rootNames: rootNames)
        let searchTypes = try ComposedUnifiedSearch.typeDefinitions()
        try merge.add(shared: searchTypes, for: ComposedUnifiedSearch.fieldName)
        let sdl = try ComposedGraphQLSDL(packages: packages, merge: merge).text
        do {
            schema = try buildSchema(source: sdl)
        } catch {
            throw .invalidComposedSchema(reason: GraphQLCompositionError.reason(of: error))
        }
        let packageSchemas = Dictionary(
            uniqueKeysWithValues: packages.map { package in (package.group.name, package.schema) })
        self.packageSchemas = packageSchemas
        gateSchemas = Dictionary(
            uniqueKeysWithValues: packageSchemas.map { name, schema in
                (name, GraphQLGateSchema(schema: runningSchemas[name] ?? schema))
            })
        unifiedSearch = try UnifiedSearchCatalog(packages: packages, searchTypes: searchTypes)
        owner = ComposedGraphQLOwner(
            groups: sortedGroups, delegations: ComposedGraphQLResolvers.delegations(of: packages))
        ComposedGraphQLResolvers.install(on: schema, groupNames: Set(sortedGroups.map(\.name)), owner: owner)
    }

    /// Gives the schema that runs the documents of each package that gives one
    /// (``GraphQLEndpoint/executableSchema``).
    ///
    /// - Parameter endpoints: The endpoint of each group with no session, with the name of its group. Of two of one
    ///   name, the first counts; the composition refuses such groups.
    /// - Returns: The schemas, by the name of the group.
    static func runningSchemas(
        of endpoints: [(String, any GraphQLEndpoint)]
    ) -> [String: GraphQLSchema] {
        Dictionary(
            endpoints.compactMap { name, endpoint in endpoint.executableSchema.map { schema in (name, schema) } }
        ) { first, _ in first }
    }

    /// Closes the schema: it releases each group, and so the graph of each group. Each copy of the schema shares
    /// the close. A run after the close gives ``ComposedGraphQLEndpointClosed``, and a run that the close stops
    /// gives it for each group that did not run.
    ///
    /// The GraphQL library keeps the object types of ``schema`` for the life of the process, but they hold no group.
    /// A feed that started before the close keeps the event stream of its package until that stream ends.
    public func close() {
        owner.close()
    }

    /// Gives the response of a run after ``close()``: one error with the code
    /// ``ComposedGraphQLEndpointClosed/closedCode``.
    ///
    /// - Parameters:
    ///   - closed: The error of the close.
    ///   - formatting: The formatting of the JSON text.
    /// - Returns: The response as JSON text.
    /// - Throws: An error from the JSON encoder.
    static func closedResponse(
        of closed: ComposedGraphQLEndpointClosed, formattedWith formatting: GraphQLJSONEncoder.OutputFormatting
    ) throws -> String {
        try GraphQLResponse(result: GraphQLResult(errors: [GroupPrePass.responseError(of: closed)]))
            .json(formattedWith: formatting)
    }

    /// The composed schema in SDL.
    public var sdl: String {
        printSchema(schema: schema)
    }
}
