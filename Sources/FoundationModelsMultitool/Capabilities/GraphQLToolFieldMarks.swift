// The field marks of the fields of an endpoint by their coordinates (Extras
// `GraphQLFieldMarks`): the marks of a field whose operations a table names,
// the marks of a read under the name of an operation or of a verb, and the
// marks of a read that runs no operation.
//
// `GraphQLCatalogGroup.derivedFieldMarks(tool:operations:selections:personOnly:parentOnly:)` gives
// the marks of the root fields of a group. This type gives the other marks: a root field
// that is not a field of the group (for example the old root field
// `rollbackTimeline`), an endpoint that has no group yet, a nested field that
// gives content, and a read. The gate gives a query field with no operation
// to no check, so each field that gives data has an operation. Each operation
// of a tool comes from the one declaration in its tool, so its facts have one
// source. A field that only reads under the name of an operation that also
// changes has the fact `read` only.

import FoundationModelsExtras
import GraphQL

/// The marks of the fields of an endpoint by their coordinates.
enum GraphQLToolFieldMarks {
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
        GraphQLFieldOperation(
            tool: tool.name, descriptor: descriptor(opString, of: tool), renamedParameters: renamedParameters)
    }

    /// The declaration of an operation of `tool`.
    ///
    /// - Parameters:
    ///   - opString: The op string.
    ///   - tool: The tool that declares the operation.
    /// - Returns: The descriptor.
    private static func descriptor(_ opString: String, of tool: any OperationDescribing) -> OperationDescriptor {
        guard let descriptor = tool.operationDescriptors.first(where: { $0.opString == opString }) else {
            // Each op string of a table of marks is the `opString` of an
            // operation of its tool.
            preconditionFailure("The tool \(tool.name) has no operation \(opString).")
        }
        return descriptor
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

    /// Gives each read of a list a mark with no operation: a read that gives
    /// no data that a rule protects, for example `Query.cursor`. The gate
    /// gives such a query field to no check, and the mark allows each viewer.
    /// A field that gives data has an operation (``addingReads(_:tool:renamedParameters:to:)``
    /// or ``verbReadMarks(_:noun:)``): the walk of `GraphQLReadCoverageTests`
    /// fails for a field with no operation that is not on its list.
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

    /// Adds to the marks of a table the reads that a field does under the name
    /// of an operation of a tool, without being the field of that operation:
    /// for example `Query.inbox` reads what `read inbox` reads, and a feed
    /// gives the ids that a list gives. A rule on the operation then sees the
    /// field. The operations that a field has already stay before the reads,
    /// and a field that gets its first operation here is not the field of that
    /// operation (`GraphQLFieldMark.isOperationField`), so the operation check
    /// reads its names from its own field.
    ///
    /// - Parameters:
    ///   - reads: The op strings that each field reads, by the coordinate of
    ///     the field.
    ///   - tool: The tool that declares the operations.
    ///   - renamedParameters: The name in the tool, then the name in the
    ///     endpoint, of each parameter with another name, by the coordinate
    ///     of the field. The default has none.
    ///   - marks: The marks of the table.
    /// - Returns: The marks with the reads.
    static func addingReads(
        _ reads: [String: [String]], tool: any OperationDescribing,
        renamedParameters: [String: [String: String]] = [:], to marks: [String: GraphQLFieldMark]
    ) -> [String: GraphQLFieldMark] {
        let added = Dictionary(
            uniqueKeysWithValues: reads.map { coordinate, opStrings in
                let operations = marks[coordinate]?.operations ?? []
                let renamed = renamedParameters[coordinate] ?? [:]
                let readOperations = opStrings.map { opString in
                    readOperation(opString, of: tool, renamedParameters: renamed)
                }
                let isOperationField = !operations.isEmpty && marks[coordinate]?.isOperationField == true
                return (
                    coordinate,
                    GraphQLFieldMark.query(
                        operations: operations + readOperations, isOperationField: isOperationField)
                )
            })
        return marks.merging(added) { _, added in added }
    }

    /// Gives each field of a table the read of the verb of a snippet that does
    /// the same work, for a read that no operation tool declares: the reads of
    /// `git` and of `environment`, and the list of the snapshots. The op is
    /// the op of a call of the verb inside a snippet (`"<verb> <noun>"`,
    /// `APISurface.Entry.journalOp`), with the noun as its tool, so one rule
    /// stops the verb and the field.
    ///
    /// - Parameters:
    ///   - verbs: The name of the verb, by the coordinate of the field.
    ///   - noun: The noun of the verbs, for example `git`.
    /// - Returns: The mark of each field, by its coordinate.
    static func verbReadMarks(_ verbs: [String: String], noun: String) -> [String: GraphQLFieldMark] {
        verbs.mapValues { verb in
            let descriptor = OperationDescriptor(
                verb: verb, noun: noun, opString: "\(verb) \(noun)", description: "The read of tools.\(noun).\(verb).",
                parameters: [], isReadOnly: true)
            return GraphQLFieldMark.query(
                operations: [GraphQLFieldOperation(tool: noun, descriptor: descriptor)], isOperationField: false)
        }
    }

    /// The operation of a field that does the read of an operation of `tool`,
    /// under the op string of the operation. An operation that only reads is
    /// as it is declared. An operation that also changes something (`read
    /// inbox` marks the messages read) gets the fact `read` only, because the
    /// field changes nothing: no rule then reads the query as a change.
    ///
    /// - Parameters:
    ///   - opString: The op string, for example `read inbox`.
    ///   - tool: The tool that declares the operation.
    ///   - renamedParameters: The name in the tool, then the name in the
    ///     endpoint, of each parameter with another name.
    /// - Returns: The operation, which only reads.
    private static func readOperation(
        _ opString: String, of tool: any OperationDescribing, renamedParameters: [String: String]
    ) -> GraphQLFieldOperation {
        let declared = descriptor(opString, of: tool)
        let read =
            declared.isReadOnly
            ? declared
            : OperationDescriptor(
                verb: declared.verb, noun: declared.noun, opString: declared.opString,
                description: declared.description, parameters: declared.parameters, isReadOnly: true,
                appParameters: declared.appParameters)
        return GraphQLFieldOperation(tool: tool.name, descriptor: read, renamedParameters: renamedParameters)
    }
}
