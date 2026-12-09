// The field marks of the fields of an endpoint by their coordinates (Extras
// `GraphQLFieldMarks`): the marks of a field whose operations a table names,
// and the marks of a read that runs no operation of a tool.
//
// `GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:)` gives
// the marks of the root fields of a group. This type gives the other marks: a root field
// that is not a field of the group (for example the old root field
// `rollbackTimeline`), an endpoint that has no group yet, a nested field that
// gives content, and a read with no operation. Each operation comes from the
// one declaration in its tool, so its facts have one source.

import FoundationModelsExtras

/// The marks of the fields of an endpoint by their coordinates.
enum GraphQLToolFieldMarks {
    /// The name of the root query type of an endpoint.
    private static let queryRoot = "Query"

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

    /// Gives each field of a table the mark with its operations: the identity
    /// set of the field.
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
                    GraphQLFieldMark(
                        operations: opStrings.map { opString in
                            operation(opString, of: tool, renamedParameters: renamed)
                        },
                        selections: (selections[coordinate] ?? []).filter { selection in
                            opStrings.contains(selection.op)
                        })
                )
            })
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
        Dictionary(uniqueKeysWithValues: coordinates.map { coordinate in (coordinate, GraphQLFieldMark(operations: [])) })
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
