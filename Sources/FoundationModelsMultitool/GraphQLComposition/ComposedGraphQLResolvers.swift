// The resolvers of the composed schema (M3 of the unified namespace; the half
// of Multitool, section 2, "The run").
//
// - The root field of a group in `Query` and in `Mutation` delegates its
//   selection to ONE package document, and gives the `data` of the package.
// - Each other field reads its RESPONSE KEY from the data of its parent: the
//   package document keeps each alias, so the data of the package has the
//   keys of the composed document.
// - An object type knows its values by the `__typename` that the package
//   document asks in each selection of an interface or a union type.
//
// The delegation awaits the package endpoint in the task of the resolver, and
// starts no detached task, so each task-local value of the call, for example
// `ToolContext.current`, reaches the resolvers of the package.
//
// The GraphQL library keeps the object types of each schema that it builds
// for the life of the process, and the composed schemas of equal groups share
// one schema. So no closure on a type holds a group or an owner: each closure
// reaches the groups through the owner in the context of the run
// (`GroupRunContext.owner`, `ComposedGraphQLOwner`).

import FoundationModelsExtras
import GraphQL

/// The resolvers of the composed schema.
enum ComposedGraphQLResolvers {
    /// The prefix of the name of each introspection type, for example `__Type`.
    private static let introspectionPrefix = "__"

    /// Gives each field of the composed schema its resolver, and each object type of a package its type check.
    ///
    /// The fields of each type get their resolver here, one time, before the schema is shared or runs a document, so
    /// the schema is immutable after this call (its lazy members, the validation, the field maps and the interfaces
    /// of each type, are filled by it).
    ///
    /// The GraphQL library keeps the object types of the schema for the life of the process, and the composed schemas
    /// of equal groups share one schema. So no closure on a type holds a group or an owner: the resolver of the root
    /// field of a group reads the owner from the context of the run, and reads the resolver of the group from it
    /// (``ComposedGraphQLOwner``).
    ///
    /// - Parameters:
    ///   - schema: The composed schema.
    ///   - groupNames: The names of the groups of the schema: the root fields that delegate to a package.
    /// - Throws: An error of the GraphQL library when a type cannot give its fields.
    static func install(on schema: GraphQLSchema, groupNames: Set<String>) throws {
        let roots = [(schema.queryType, OperationType.query), (schema.mutationType, OperationType.mutation)]
        for case let type as GraphQLObjectType in schema.typeMap.values
        where !type.name.hasPrefix(introspectionPrefix) {
            let operation = roots.first { root, _ in root?.name == type.name }?.1
            let fields = try type.fields()
            for (name, definition) in fields {
                definition.resolve =
                    operation.map { operation in
                        rootFieldResolve(named: name, in: operation, groupNames: groupNames)
                    } ?? responseKeyResolve
            }
            type.fields = { fields }
            if operation == nil {
                type.isTypeOf = isTypeOf(typeNamed: type.name)
            }
        }
        // The first `graphql` run on a schema validates it and keeps the errors in a member that the library does not
        // guard, and reads the field maps and the interfaces of each type into their caches. Do it here, before the
        // schema is shared, so no two runs write them at the same time.
        _ = validateSchema(schema: schema)
    }

    /// Gives the resolver of one root field: the delegation of a group, the unified search of the field `search` in
    /// `Query`, or `nil` (the default resolver) for each other root field.
    ///
    /// - Parameters:
    ///   - name: The name of the root field.
    ///   - operation: The root type.
    ///   - groupNames: The names of the groups of the schema.
    /// - Returns: The resolver, or `nil`.
    private static func rootFieldResolve(
        named name: String, in operation: OperationType, groupNames: Set<String>
    ) -> GraphQLFieldResolve? {
        if groupNames.contains(name) {
            return rootResolve(of: name, in: operation)
        }
        return operation == .query && name == ComposedUnifiedSearch.fieldName ? searchResolve : nil
    }

    /// Gives the resolver of the root field of one group in one root type: it reads the resolver of the group from
    /// the owner of the run, and runs it.
    ///
    /// - Parameters:
    ///   - group: The name of the group: the name of the root field.
    ///   - operation: The root type.
    /// - Returns: The resolver. It throws ``ComposedGraphQLEndpointClosed`` after the close of the owner, and
    ///   `INTERNAL` when the engine ran the composed schema with no run context.
    private static func rootResolve(of group: String, in operation: OperationType) -> GraphQLFieldResolve {
        { source, arguments, context, info in
            let (run, _) = try runContext(of: context, info: info)
            return try await run.owner.delegation(of: group, in: operation)(source, arguments, context, info)
        }
    }

    /// Gives the resolver of the root field of each group, by the root type, then by the name of the group.
    ///
    /// - Parameters:
    ///   - groups: The groups.
    ///   - packageRootTypeNames: The name of the root type of the package of each group, by the root type, then by
    ///     the name of the group (``ComposedSchemaParts/packageRootTypeNames``).
    /// - Returns: The resolvers of the query type and of the mutation type.
    static func delegations(
        of groups: [GraphQLCatalogGroup], packageRootTypeNames: [OperationType: [String: String]]
    ) -> [OperationType: [String: GraphQLFieldResolve]] {
        packageRootTypeNames.mapValues { rootTypeNames in
            Dictionary(
                groups.compactMap { group in
                    rootTypeNames[group.name].map { name in
                        (group.name, delegation(to: group, packageRootTypeName: name))
                    }
                }
            ) { first, _ in first }
        }
    }

    // MARK: - The resolvers

    /// Reads the response key of the field from the data of its parent, a value that a package gave, or the name of
    /// the field from a value that the composer made (``FieldNamedValue``).
    static let responseKeyResolve: GraphQLFieldResolve = { source, _, _, info in
        if let value = source as? FieldNamedValue {
            return engineValue(of: value.fields[info.fieldName], as: info.returnType, fieldNamed: true)
        }
        guard case .key(let key)? = info.path.elements.last, let fields = (source as? Map)?.dictionary else {
            return nil
        }
        return engineValue(of: fields[key] ?? .null, as: info.returnType)
    }

    /// The resolver of the root field `search` of the unified search (``ComposedUnifiedSearch``).
    ///
    /// - In a planning run, it keeps the request of its selection, and gives an empty result: no group runs.
    /// - In a delegating run, it gives the result that the fan-out of the call made for its selection
    ///   (``ComposedGraphQLSchema/searchOutcomes(of:in:)``).
    static let searchResolve: GraphQLFieldResolve = { _, arguments, context, info in
        let (run, key) = try runContext(of: context, info: info)
        switch run.phase {
        case .planning:
            run.keep(UnifiedSearchRequest(responseKey: key, arguments: arguments))
            return try FieldNamedValue(encoding: FoundationModelsExtras.SearchResult(sections: []))
        case .delegating:
            guard let result = run.searchResult(underKey: key) else {
                let message = "The fan-out of the unified search did not run the selection \(key)."
                MultitoolTelemetry.logger.error("\(message)")
                assertionFailure(message)
                throw GraphQLToolkitError.internalFailure(detail: message)
            }
            return try FieldNamedValue(encoding: result)
        }
    }

    /// Gives the context of the run and the response key of a root field that the composer resolves.
    ///
    /// - Parameters:
    ///   - context: The context that the engine gives the resolver.
    ///   - info: The resolve info of the field.
    /// - Returns: The context of the run, and the response key of the field.
    /// - Throws: `INTERNAL` when the engine ran the composed schema with no run context.
    private static func runContext(
        of context: any Sendable, info: GraphQLResolveInfo
    ) throws -> (run: GroupRunContext, key: String) {
        guard let run = context as? GroupRunContext, case .key(let key)? = info.path.elements.last else {
            throw GraphQLToolkitError.internalFailure(detail: "The composed schema ran with no run context.")
        }
        return (run, key)
    }

    /// Gives the resolver of the root field of a group.
    ///
    /// - In a planning run, it writes the ONE package document of its selection, keeps it as the plan of the
    ///   selection, and gives `null`: no package runs.
    /// - In a delegating run, it sends the checked package document of its selection to the endpoint of the group
    ///   for the session of the call, with the viewer of the call, and gives the `data`.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - packageRootTypeName: The name of the root type of the package document, for example `Query`. A fragment
    ///     on the group type moves onto it.
    /// - Returns: The resolver.
    static func delegation(to group: GraphQLCatalogGroup, packageRootTypeName: String) -> GraphQLFieldResolve {
        { _, _, context, info in
            let (run, key) = try runContext(of: context, info: info)
            switch run.phase {
            case .planning:
                run.keep(
                    try plan(of: group, underKey: key, packageRootTypeName: packageRootTypeName, run: run, info: info))
                return nil
            case .delegating(let delegations):
                return try await delegate(delegations[key], of: group, underKey: key, run: run)
            }
        }
    }

    /// Writes the plan of one group selection: the ONE package document of the selection.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - key: The response key of the group in the composed document.
    ///   - packageRootTypeName: The name of the root type of the package document.
    ///   - run: The context of the run.
    ///   - info: The resolve info of the root field of the group.
    /// - Returns: The plan.
    /// - Throws: An error of the GraphQL engine when the written text does not parse.
    private static func plan(
        of group: GraphQLCatalogGroup, underKey key: String, packageRootTypeName: String, run: GroupRunContext,
        info: GraphQLResolveInfo
    ) throws -> GroupSelectionPlan {
        let writer = PackageDocumentWriter(
            schema: info.schema, fragments: info.fragments, typenameAlias: run.typenameAlias)
        let document = try writer.groupDocument(
            of: info.fieldASTs, in: group, packageRootTypeName: packageRootTypeName, operation: info.operation,
            variables: info.variableValues.compactMapValues { value in value as? Map })
        return GroupSelectionPlan(
            responseKey: key, group: group, operation: info.operation.operation, document: document)
    }

    /// Sends the checked package document of one group selection to its package, and gives the `data`.
    ///
    /// - Parameters:
    ///   - delegation: The checked delegation of the selection, or `nil` when the pre-pass did not check it.
    ///   - group: The group.
    ///   - key: The response key of the group in the composed document.
    ///   - run: The context of the run.
    /// - Returns: The `data` of the package, or an empty object for a selection that asks nothing of the package.
    /// - Throws: `INTERNAL` for a selection that the pre-pass did not check, a fault of the package endpoint, or
    ///   ``GroupDataMissing`` when the package gives no `data`.
    private static func delegate(
        _ delegation: GroupDelegation?, of group: GraphQLCatalogGroup, underKey key: String, run: GroupRunContext
    ) async throws -> Map {
        switch delegation {
        case nil:
            throw GraphQLToolkitError.internalFailure(
                detail: "The gate pre-pass did not check the selection \(key) of the group \(group.name).")
        case .empty?:
            return Map.dictionary([:])
        case .package(let document, let endpoint, let noticePath)?:
            let viewer = run.viewer
            let json = try await endpoint.execute(
                query: document.text, variables: document.variables, operationName: nil, viewer: viewer)
            let response = try PackageResponse(json: json)
            run.collect(response, underGroupKey: key, ofGroup: group.name, noticePath: noticePath)
            guard let data = response.data else {
                throw GroupDataMissing(group: group.name, responseKey: key)
            }
            return data
        }
    }

    /// Gives the type check of an object type: a value with the `__typename` that the package document asked under
    /// the alias of the run (``GroupRunContext/typenameAlias``, the root value of the run) is of the type of that
    /// name, and a value with none is of the type that the field gives.
    ///
    /// - Parameter name: The name of the object type.
    /// - Returns: The type check.
    static func isTypeOf(typeNamed name: String) -> GraphQLIsTypeOf {
        { source, info in
            guard let alias = (info.rootValue as? GroupRunContext)?.typenameAlias else {
                return true
            }
            return (source as? Map)?.dictionary?[alias]?.string.map { typename in typename == name } ?? true
        }
    }

    /// Gives a value of a package in the form that the GraphQL engine completes: `nil` for `null`, a Swift array for
    /// a value of a list type, and the value itself for an object or a leaf. A leaf value stays a `Map`, also when it
    /// is a JSON list, for example `[1, null]` of the `JSON` scalar.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - type: The type of the field in the composed schema.
    ///   - fieldNamed: `true` for a value that the composer made: each object becomes a ``FieldNamedValue``, so that
    ///     the engine reads its fields by their names. The default is `false`.
    /// - Returns: The value for the engine.
    static func engineValue(of value: Map, as type: any GraphQLType, fieldNamed: Bool = false) -> (any Sendable)? {
        switch (value, type) {
        case (.undefined, _), (.null, _): nil
        case (_, let nonNull as GraphQLNonNull): engineValue(of: value, as: nonNull.ofType, fieldNamed: fieldNamed)
        case (.array(let items), let list as GraphQLList):
            items.map { item in engineValue(of: item, as: list.ofType, fieldNamed: fieldNamed) }
        case (_, is GraphQLObjectType) where fieldNamed: FieldNamedValue(fields: value)
        default: value
        }
    }
}

/// The error of the root field of a group whose package gave no `data`, because a field of the package that is not
/// null failed.
///
/// The package response has the errors of that failure, and the composed response gives them. So the composed run
/// gives this error only when the package response has no error.
struct GroupDataMissing: CodedError, Equatable {
    /// The name of the group.
    let group: String

    /// The response key of the group in the composed document.
    let responseKey: String

    /// The code of the error.
    var code: String {
        GraphQLToolkitError.internalFailure(detail: message).code
    }

    /// The message of the error.
    var message: String {
        "The package of the group \(group) gave no data and no error."
    }
}
