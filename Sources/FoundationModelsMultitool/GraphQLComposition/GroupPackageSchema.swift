// The static SDL of one catalog group, parsed and built, for the composition
// of the one schema (M3 of the unified namespace).

import FoundationModelsExtras
import GraphQL

/// The static SDL of one catalog group: its parsed document, the schema that
/// it builds, and the definitions of its root fields.
struct GroupPackageSchema {
    /// The group.
    let group: GraphQLCatalogGroup

    /// The SDL of the built schema of the group, parsed: each type extension of the SDL of the group (`extend type
    /// X`) is in the definition of its type, so the merge and the look-up of the root fields read the types as the
    /// package builds them.
    let document: Document

    /// The schema that the SDL builds.
    let schema: GraphQLSchema

    /// The built SDL of the groups of the process: each SDL is parsed and built one time.
    static let sharedCache = GroupPackageSchemaCache()

    /// Parses and builds the static SDL of a group, or reads the result of an earlier build of the same SDL.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - cache: The cache of the built SDL. The default is the cache of the process.
    /// - Throws: ``GraphQLCompositionError/invalidGroupSchema(group:reason:)`` when the SDL does not parse or does
    ///   not build a schema, and ``GraphQLCompositionError/duplicateGroupField(group:name:fields:)`` when a standard
    ///   field and an extra field of one name name two package root fields.
    init(
        group: GraphQLCatalogGroup, cache: GroupPackageSchemaCache = GroupPackageSchema.sharedCache
    ) throws(GraphQLCompositionError) {
        self.group = group
        switch cache.value(for: group.sdl, compute: { BuiltGroupSDL.build(group.sdl) }) {
        case .success(let built):
            document = built.document
            schema = built.schema
        case .failure(let failure):
            throw .invalidGroupSchema(group: group.name, reason: failure.reason)
        }
        try refuseDuplicateGroupFields()
    }

    /// Refuses a name of the group that two package root fields have: a standard field and an extra field of one
    /// name in one root type, each with another package root field. The final naming rule of a group field (the
    /// coordinator, 2026-12-08) refuses such a collision when the schema is built.
    ///
    /// - Throws: ``GraphQLCompositionError/duplicateGroupField(group:name:fields:)`` for the first such name, in the
    ///   order of the root types and then of the names.
    private func refuseDuplicateGroupFields() throws(GraphQLCompositionError) {
        let declaredFields = [
            (OperationType.query, group.standardFields.query, group.extraFields.query),
            (.mutation, group.standardFields.mutation, group.extraFields.mutation),
        ]
        for (operation, standardFields, extraFields) in declaredFields {
            let rootName = rootTypeName(of: operation)
            for (name, standardField) in standardFields.sorted(by: { first, second in first.key < second.key }) {
                guard let extraField = extraFields[name], extraField != standardField else { continue }
                throw .duplicateGroupField(
                    group: group.name, name: name,
                    fields: [standardField, extraField].map { field in "\(rootName).\(field)" }.sorted())
            }
        }
    }

    /// The name of the root type of an operation in the SDL, or the
    /// conventional name when the SDL has no such root type.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The name, for example `Query`.
    func rootTypeName(of operation: OperationType) -> String {
        rootType(of: operation)?.name ?? operation.conventionalRootTypeName
    }

    /// The names of the root types that the SDL has.
    var rootTypeNames: Set<String> {
        Set(OperationType.allCases.compactMap { operation in rootType(of: operation)?.name })
    }

    /// The type definitions of the SDL that are not root types, in the order
    /// of the SDL.
    var namedTypeDefinitions: [any TypeDefinition] {
        let roots = rootTypeNames
        return document.definitions
            .compactMap { definition in definition as? any TypeDefinition }
            .filter { definition in !roots.contains(definition.name.value) }
    }

    /// The directive definitions of the SDL, in the order of the SDL.
    var directiveDefinitions: [DirectiveDefinition] {
        document.definitions.compactMap { definition in definition as? DirectiveDefinition }
    }

    /// Gives the definition of a root field of the SDL.
    ///
    /// - Parameters:
    ///   - name: The name of the root field, for example `trashNote`.
    ///   - operation: The root type of the field.
    ///   - groupField: The name of the field in the group, for the text of the error.
    /// - Returns: The definition of the field.
    /// - Throws: ``GraphQLCompositionError/missingPackageField(group:field:packageField:)`` when the root type of
    ///   the SDL has no such field.
    func rootField(
        named name: String, of operation: OperationType, forGroupField groupField: String
    ) throws(GraphQLCompositionError) -> FieldDefinition {
        let rootName = rootTypeName(of: operation)
        let field = document.definitions
            .compactMap { definition in definition as? ObjectTypeDefinition }
            .filter { definition in definition.name.value == rootName }
            .flatMap(\.fields)
            .first { field in field.name.value == name }
        guard let field else {
            throw .missingPackageField(group: group.name, field: groupField, packageField: "\(rootName).\(name)")
        }
        return field
    }

    /// Gives the definition of an object type of the SDL.
    ///
    /// - Parameter name: The name of the type, for example `NotePage`.
    /// - Returns: The definition, or `nil` when the SDL has no object type of that name.
    func objectTypeDefinition(named name: String) -> ObjectTypeDefinition? {
        document.definitions.compactMap { definition in definition as? ObjectTypeDefinition }
            .first { definition in definition.name.value == name }
    }

    /// The root type of an operation in the schema of the SDL.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The root type, or `nil` when the SDL has none.
    private func rootType(of operation: OperationType) -> GraphQLObjectType? {
        schema.rootType(of: operation)
    }
}

extension GraphQLSchema {
    /// The root type of an operation.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The root type, or `nil` when the schema has none.
    func rootType(of operation: OperationType) -> GraphQLObjectType? {
        switch operation {
        case .query: queryType
        case .mutation: mutationType
        case .subscription: subscriptionType
        }
    }
}

extension GraphQLCompositionError {
    /// Gives the text of an error of the GraphQL engine for a refusal.
    ///
    /// - Parameter error: The error.
    /// - Returns: The message of a `GraphQLError`, or the text of another error.
    static func reason(of error: any Error) -> String {
        (error as? GraphQLError)?.message ?? String(describing: error)
    }
}

extension OperationType {
    /// The conventional name of the root type of the operation: `Query`,
    /// `Mutation` or `Subscription`. The composed schema gives its root types
    /// these names.
    var conventionalRootTypeName: String {
        switch self {
        case .query: "Query"
        case .mutation: "Mutation"
        case .subscription: "Subscription"
        }
    }
}

extension GraphQLCatalogGroup {
    /// Gives the package root field of each field of the group in one root
    /// type: for a query and a mutation, the standard fields and the extra
    /// fields, where a standard field and an extra field of one name are one
    /// field (the composition refuses two of one name with two package root
    /// fields); for a subscription, the feeds.
    ///
    /// - Parameter operation: The root type.
    /// - Returns: The package root field of each field, by the name of the field in the composed schema.
    func packageFields(of operation: OperationType) -> [String: String] {
        switch operation {
        case .query: standardFields.query.merging(extraFields.query) { standard, _ in standard }
        case .mutation: standardFields.mutation.merging(extraFields.mutation) { standard, _ in standard }
        case .subscription: feeds
        }
    }

    /// Gives the name of the group type of the group in a root type.
    ///
    /// - Parameter operation: The root type.
    /// - Returns: `<Group>Query` or `<Group>Mutation`, or `nil` for a subscription, whose feeds are root fields.
    func typeName(of operation: OperationType) -> String? {
        switch operation {
        case .query: queryTypeName
        case .mutation: mutationTypeName
        case .subscription: nil
        }
    }
}
