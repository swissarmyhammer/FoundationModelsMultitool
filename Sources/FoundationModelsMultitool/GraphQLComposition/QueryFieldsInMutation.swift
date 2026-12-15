// The query fields of a composed mutation document (forgiving tools).
//
// A model sometimes sends a read in a mutation document, for example
// `mutation { kanban { show(id: "x") { title } } }`. The mutation type of the
// group has no `show`, so the engine refuses the document ('KanbanMutation
// has no field "show"'), though the field is on the query type of the group
// (bench default24b, django-13925).
//
// When each group field of a mutation operation is a field of the query type
// and not of the mutation type, the operation runs as a query, with a warning.
// When the operation mixes mutation fields and query fields, it is refused
// before anything runs, with a correction that says to send the query fields
// in a query of their own: a write and a read of one document have no order
// that the caller can see.

import FoundationModelsExtras
import GraphQL

/// Runs a mutation operation of query fields only as a query, and refuses a mutation operation that mixes query
/// fields and mutation fields.
enum QueryFieldsInMutation {
    /// The code of the warning of a mutation that ran as a query.
    static let warningCode = "QUERY_FIELD_IN_MUTATION"

    /// The keyword of a mutation operation.
    private static let mutationKeyword = "mutation"

    /// The keyword of a query operation.
    private static let queryKeyword = "query"

    /// A document whose mutation operations of query fields became query operations.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// The path of each query field, for example `kanban.show`.
        let paths: [String]

        /// The warning of the response that names the query fields.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "The mutation selected only fields of the query type: \(paths.joined(separator: ", ")). "
                    + "It ran as a query. Send a read as query { ... } and a write as mutation { ... }.",
                code: warningCode)
        }
    }

    /// The fields of one mutation operation, by kind.
    private struct Kinds {
        /// The paths of the fields of the mutation type.
        var mutationPaths: [String] = []

        /// The query fields, each with its path and its text for the correction, for example `notes { show }`.
        var queryFields: [(path: String, group: String, field: String)] = []
    }

    /// Gives the document with each mutation operation of query fields as a query, or the refusal of a mutation that
    /// mixes query fields and mutation fields.
    ///
    /// The document must be one that ``GraphQLDocumentDoor`` admitted: the door gives a document with no locations,
    /// so this parse reads the text again.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The rewritten document, the coded refusal, or `nil` when no mutation operation selects a query
    ///   field or the text does not parse.
    static func rewritten(_ query: String, schema: GraphQLSchema) -> Result<Outcome, GraphQLError>? {
        guard let document = try? parse(source: query), let queryType = schema.queryType else {
            return nil
        }
        let keyword = Array(mutationKeyword.utf8)
        var bytes = Array(query.utf8)
        var offsets: [Int] = []
        var paths: [String] = []
        for case let operation as OperationDefinition in document.definitions where operation.operation == .mutation {
            let kinds = Self.kinds(of: operation.selectionSet, queryType: queryType, mutationType: schema.mutationType)
            guard !kinds.queryFields.isEmpty else {
                continue
            }
            guard kinds.mutationPaths.isEmpty else {
                return .failure(refusal(of: kinds))
            }
            guard let start = operation.loc?.start, start + keyword.count <= bytes.count,
                Array(bytes[start..<start + keyword.count]) == keyword
            else {
                continue
            }
            offsets.append(start)
            paths += kinds.queryFields.map(\.path)
        }
        guard !offsets.isEmpty else {
            return nil
        }
        for start in offsets.sorted(by: >) {
            bytes.replaceSubrange(start..<start + keyword.count, with: Array(queryKeyword.utf8))
        }
        return .success(Outcome(query: String(decoding: bytes, as: UTF8.self), paths: paths))
    }

    /// Sorts the fields of the group selections of a mutation operation into mutation fields and query fields.
    ///
    /// A root field that the mutation type has is a group: each of its fields is a mutation field when the group
    /// type of the mutation has it, and a query field when only the group type of the query has it. A root field that
    /// only the query type has is a query field. A field that neither type has stays for the validation.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set of the operation.
    ///   - queryType: The query type of the schema.
    ///   - mutationType: The mutation type of the schema, or `nil`.
    /// - Returns: The fields by kind.
    private static func kinds(
        of selectionSet: SelectionSet, queryType: GraphQLObjectType, mutationType: GraphQLObjectType?
    ) -> Kinds {
        let queryRoot = (try? queryType.fields()) ?? [:]
        let mutationRoot = (try? mutationType?.fields()) ?? [:]
        var kinds = Kinds()
        for case let root as Field in selectionSet.selections where !root.name.value.hasPrefix("__") {
            let name = root.name.value
            guard let mutationField = mutationRoot[name] else {
                if queryRoot[name] != nil {
                    kinds.queryFields.append((name, name, ""))
                }
                continue
            }
            let mutationGroup = fields(of: getNamedType(type: mutationField.type))
            let queryGroup = fields(of: getNamedType(type: queryRoot[name]?.type))
            for case let field as Field in root.selectionSet?.selections ?? [] where !field.name.value.hasPrefix("__") {
                let path = "\(name).\(field.name.value)"
                if mutationGroup?[field.name.value] != nil {
                    kinds.mutationPaths.append(path)
                } else if queryGroup?[field.name.value] != nil {
                    kinds.queryFields.append((path, name, field.name.value))
                }
            }
        }
        return kinds
    }

    /// Gives the fields of an object type.
    ///
    /// - Parameter type: The type, or `nil`.
    /// - Returns: The fields, or `nil` for a type that is not an object type.
    private static func fields(of type: GraphQLNamedType?) -> GraphQLFieldMap? {
        (type as? GraphQLObjectType).flatMap { object in try? object.fields() }
    }

    /// Gives the refusal of a mutation that mixes query fields and mutation fields.
    ///
    /// - Parameter kinds: The fields of the mutation by kind.
    /// - Returns: The error with the code `GRAPHQL_VALIDATION_FAILED`.
    private static func refusal(of kinds: Kinds) -> GraphQLError {
        let example = kinds.queryFields.first.map { field in
            field.field.isEmpty ? "query { \(field.group) { ... } }" : "query { \(field.group) { \(field.field) ... } }"
        } ?? "query { ... }"
        let message =
            "The mutation selects fields of the query type: \(kinds.queryFields.map(\.path).joined(separator: ", ")), "
            + "next to the mutation fields \(kinds.mutationPaths.joined(separator: ", ")). Nothing ran. Send the "
            + "query fields in a query of their own, for example \(example), and the mutation fields in the mutation."
        return GraphQLError(message: message).coded(as: GraphQLToolkitError.graphQLValidationFailed(detail: message))
    }
}
