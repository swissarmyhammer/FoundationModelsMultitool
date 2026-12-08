// The one GraphQL schema of the catalog groups (M3 of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", parts 4, 5 and 7; the half
// of Multitool, section 2).
//
// The composition reads only the STATIC SDL of each group, so it runs with no
// session and no model: a host composes the schema with it, and the doctor
// of a host checks the groups with the same path.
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

    /// The groups of the schema, in the order of their names.
    public let groups: [GraphQLCatalogGroup]

    /// Composes the one schema from the static SDL of each group.
    ///
    /// Equal definitions of one type merge; their descriptions are not
    /// compared, and the description of the group that comes first by name
    /// stays. The composition calls no endpoint resolver of a group.
    ///
    /// - Parameter groups: The groups, in any order.
    /// - Throws: ``GraphQLCompositionError/duplicateGroup(name:)`` for two groups of one name,
    ///   ``GraphQLCompositionError/invalidGroupSchema(group:reason:)`` for a group SDL that does not build,
    ///   ``GraphQLCompositionError/duplicateGroupField(group:name:fields:)`` for a standard field and an extra field
    ///   of one name with two package root fields,
    ///   ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` for a group field or a feed with
    ///   no package root field, ``GraphQLCompositionError/typeClash(type:groups:)`` for two different definitions of
    ///   one type, and ``GraphQLCompositionError/invalidComposedSchema(reason:)`` when the composed SDL does not
    ///   build.
    public init(groups: [GraphQLCatalogGroup]) throws(GraphQLCompositionError) {
        let sortedGroups = groups.sorted { first, second in first.name < second.name }
        if let duplicate = zip(sortedGroups, sortedGroups.dropFirst()).first(where: { $0.name == $1.name }) {
            throw .duplicateGroup(name: duplicate.0.name)
        }
        let packages = try sortedGroups.map { group throws(GraphQLCompositionError) in
            try GroupPackageSchema(group: group)
        }
        let reservedNames = Dictionary(
            sortedGroups.flatMap { group in [(group.queryTypeName, group.name), (group.mutationTypeName, group.name)] }
        ) { first, _ in first }
        let rootNames = Set(OperationType.allCases.map(\.conventionalRootTypeName))
        let merge = try GroupTypeMerge(packages: packages, reservedNames: reservedNames, rootNames: rootNames)
        let sdl = try ComposedGraphQLSDL(packages: packages, merge: merge).text
        do {
            schema = try buildSchema(source: sdl)
        } catch {
            throw .invalidComposedSchema(reason: GraphQLCompositionError.reason(of: error))
        }
        ComposedGraphQLResolvers.install(on: schema, packages: packages)
        self.groups = sortedGroups
    }

    /// The composed schema in SDL.
    public var sdl: String {
        printSchema(schema: schema)
    }
}
