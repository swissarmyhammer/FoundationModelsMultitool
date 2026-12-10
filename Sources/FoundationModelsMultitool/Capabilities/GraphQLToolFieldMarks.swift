// The field marks of the fields of an endpoint by their coordinates (Extras
// `GraphQLFieldMarks`): the marks of a field whose operations a table names,
// and the marks of a read that runs no operation of a tool.
//
// `GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)` gives
// the marks of the root fields of a group. This type gives the other marks: a root field
// that is not a field of the group (for example the old root field
// `rollbackTimeline`), an endpoint that has no group yet, a nested field that
// gives content, and a read with no operation. Each operation comes from the
// one declaration in its tool, so its facts have one source.

import FoundationModelsExtras
import GraphQL

/// The marks of the fields of an endpoint by their coordinates.
enum GraphQLToolFieldMarks {
    /// The name of the root query type of an endpoint.
    private static let queryRoot = "Query"

    /// The mutation fields of each group of this package that only a person
    /// can select (Extras `GraphQLFieldMark.personOnly`): none. A name is the
    /// name of the field in the group (for example `add` of `files`) for a
    /// mark that the group derives, and the name of the root field of the
    /// endpoint (for example `startSession`) for a mark of a table
    /// (``marks(_:tool:renamedParameters:selections:)``).
    ///
    /// The mark STATES the behavior of `main` before 2026-12-09, and changes
    /// nothing (the rule of the coordinator for `personOnly` and
    /// `parentOnly`, 2026-12-09; TestudoApp D100 (a): "The agent can do
    /// everything"). Then no mark of this package was
    /// person only, so a model could run each mutation of `files`,
    /// `snapshots`, `sessions` and `mcpServers` through `graphql`, with the
    /// rule gate. The rule gate, `UNKNOWN_CALLER` and a final denial at each
    /// door stay.
    static let personOnlyFields: Set<String> = []

    /// The mutation fields of each group of this package that a child agent
    /// run cannot select (Extras `GraphQLFieldMark.parentOnly`): none. A name
    /// is as for ``personOnlyFields``.
    ///
    /// The mark STATES the behavior of `main` before 2026-12-09, as for
    /// ``personOnlyFields``: then no mark of this package was parent only, so
    /// `ComposedGraphQLGate.isChildRun` refused no field, and a child run
    /// could run each mutation of each group.
    static let parentOnlyFields: Set<String> = []

    /// Makes a tool that the marks read: the marks read only the
    /// declarations of its operations, and run none of them.
    ///
    /// - Parameter make: Makes the tool.
    /// - Returns: The tool.
    static func describingTool<Described: OperationDescribing>(_ make: () throws -> Described) -> Described {
        do {
            return try make()
        } catch {
            // The operations of a tool are a static list, and the tests of the
            // tool build it: a schema that does not fuse is an error of the code.
            preconditionFailure("The operations of the tool \(Described.self) do not fuse into one schema: \(error)")
        }
    }

    /// The operation of a field of `tool` with an op string.
    ///
    /// - Parameters:
    ///   - opString: The op string, for example `read file`.
    ///   - tool: The tool that declares the operation.
    ///   - renamedParameters: The name in the tool, then the name in the
    ///     endpoint, of each parameter with another name. The default has
    ///     none.
    /// - Returns: The operation, with the facts of its one declaration.
    static func operation(
        _ opString: String, of tool: any OperationDescribing, renamedParameters: [String: String] = [:]
    ) -> GraphQLFieldOperation {
        guard let descriptor = tool.operationDescriptors.first(where: { $0.opString == opString }) else {
            // Each op string of a table of marks is the `opString` of an
            // operation of its tool.
            preconditionFailure("The tool \(tool.name) has no operation \(opString).")
        }
        return GraphQLFieldOperation(tool: tool.name, descriptor: descriptor, renamedParameters: renamedParameters)
    }

    /// Gives the marks that a group derives from the operations of a tool
    /// (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)`),
    /// with ``personOnlyFields`` and ``parentOnlyFields``: the one place where
    /// a group of this package states them.
    ///
    /// - Parameters:
    ///   - group: The group with no marks.
    ///   - tool: The tool that declares the operations.
    ///   - operations: The op strings of the operations of each field that
    ///     the group cannot derive, by the name of the field in the group.
    ///     The default has none.
    /// - Returns: The mark of each field, by its coordinate.
    static func derivedMarks(
        of group: GraphQLCatalogGroup, tool: any OperationDescribing, operations: [String: [String]] = [:]
    ) -> [String: GraphQLFieldMark] {
        group.derivedFieldMarks(
            tool: tool, operations: operations, personOnly: personOnlyFields, parentOnly: parentOnlyFields)
    }

    /// Gives each field of a table the mark with its operations: the identity
    /// set of the field. A mutation field states ``personOnlyFields`` and
    /// ``parentOnlyFields``; each other field gets the mark of a query
    /// (`GraphQLFieldMark.query`).
    ///
    /// - Parameters:
    ///   - operations: The op strings of the operations whose work each field
    ///     does, the main operation first, by the coordinate of the field, for
    ///     example `Session.messages`.
    ///   - tool: The tool that declares the operations.
    ///   - renamedParameters: The name in the tool, then the name in the
    ///     endpoint, of each parameter with another name, by the coordinate
    ///     of the field. Each operation of the field gets them. The default
    ///     has none.
    ///   - selections: How the input of a field selects one operation of its
    ///     set (`GraphQLFieldMark.selections`), by the coordinate of the
    ///     field. A field keeps only the selections of the operations of its
    ///     set, as `derivedFieldMarks` does. The default has none.
    /// - Returns: The mark of each field, by its coordinate.
    static func marks(
        _ operations: [String: [String]], tool: any OperationDescribing,
        renamedParameters: [String: [String: String]] = [:], selections: [String: [GraphQLInputSelection]] = [:]
    ) -> [String: GraphQLFieldMark] {
        Dictionary(
            uniqueKeysWithValues: operations.map { coordinate, opStrings in
                let renamed = renamedParameters[coordinate] ?? [:]
                return (
                    coordinate,
                    mark(
                        of: coordinate,
                        operations: opStrings.map { opString in
                            operation(opString, of: tool, renamedParameters: renamed)
                        },
                        selections: (selections[coordinate] ?? []).filter { selection in
                            opStrings.contains(selection.op)
                        })
                )
            })
    }

    /// Gives the mark of a field with its operations: a mutation field states
    /// ``personOnlyFields`` and ``parentOnlyFields``, and each other field
    /// gets the mark of a query.
    ///
    /// - Parameters:
    ///   - coordinate: The coordinate of the field, for example
    ///     `Mutation.addSession`.
    ///   - operations: The operations, the main operation first.
    ///   - selections: How the input of the field selects one operation.
    /// - Returns: The mark.
    private static func mark(
        of coordinate: String, operations: [GraphQLFieldOperation], selections: [GraphQLInputSelection]
    ) -> GraphQLFieldMark {
        let mutationPrefix = "\(OperationType.mutation.conventionalRootTypeName)."
        guard coordinate.hasPrefix(mutationPrefix) else {
            return .query(operations: operations, selections: selections)
        }
        let field = String(coordinate.dropFirst(mutationPrefix.count))
        return GraphQLFieldMark(
            operations: operations, parentOnly: parentOnlyFields.contains(field),
            personOnly: personOnlyFields.contains(field), selections: selections)
    }

    /// Gives each read of a list a mark with no operation: a read that no
    /// operation of a tool does, for example `Query.cursor` or a feed. The
    /// gate gives such a query field or feed to no check, and the mark allows
    /// each viewer.
    ///
    /// - Parameter coordinates: The root query or subscription fields, each as
    ///   `Type.field`.
    /// - Returns: The mark of each field, by its coordinate.
    static func readMarks(of coordinates: [String]) -> [String: GraphQLFieldMark] {
        Dictionary(
            uniqueKeysWithValues: coordinates.map { coordinate in
                (coordinate, GraphQLFieldMark.query(operations: []))
            })
    }

    /// Gives each root query field of a list a mark with no operation
    /// (``readMarks(of:)``).
    ///
    /// - Parameter fields: The names of the root query fields, for example
    ///   `status`.
    /// - Returns: The mark of each field, by its coordinate, for example
    ///   `Query.status`.
    static func queryReadMarks(of fields: [String]) -> [String: GraphQLFieldMark] {
        readMarks(of: fields.map { field in "\(queryRoot).\(field)" })
    }
}
