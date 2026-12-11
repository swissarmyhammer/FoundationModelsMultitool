// The reads of the object that a mutation returns (card ^xybq31d; the
// coordinator: content is covered through each door).
//
// A query that gives an object runs the read of its root field, for example
// `show session` for `Query.session`. The fields of that object then have no
// mark of their own. A mutation that returns the same object runs only the
// operation of its change. So a caller that can change a session, and cannot
// read it, would get its title and each other fact from the change.
//
// So the gate pre-pass gives the gate, for a mutation document only, one more
// mark for each field of such a type: the read of the query that gives the
// object. A field that has a mark keeps its operations, and gets that read
// too. The gate refuses the whole document before any field runs, so a denied
// read changes nothing. The field `id` gets no mark: a caller that can change
// and cannot read selects only the id.
//
// The mutations that return such an object:
//
// - `sessions`: `addSession`, `startSession`, `updateSession`, `tagSession`,
//   `untagSession`, `trashSession`, `restoreSession`, `forkSession` and
//   `continueExternalSession` (a `Session`); `addShare`, `updateShare` and
//   `removeShare` (a `SessionShare`).
// - `files`: `addFile`, `updateFile`, `trashFile` and `removeFile` (a `File`).
// - `mcpServers`: `addMCPServer`, `updateMCPServer`, `trashMCPServer` and
//   `restoreMCPServer` (an `MCPServer`).
// - `snapshots`: `takeSnapshot`, `rollbackSnapshot` and `rollbackTimeline` (a
//   `Snapshot`).
//
// The other mutations return ids, counts and the facts of their own change, or
// a type whose fields have their marks (`SendReceipt.target`), or messages,
// whose read is the operation of the mutation (`updateMessage`, which runs
// `read inbox`).

import FoundationModelsExtras
import GraphQL

/// The marks of the objects that the mutations of the groups of this package
/// return.
enum MutationReturnReads {
    /// The query that gives an object of each type that a mutation returns, by
    /// the name of the type, by the name of the group. The operations of that
    /// query read the object.
    static let queries: [String: [String: String]] = [
        SessionsGraph.endpointName: ["Session": "Query.session", "SessionShare": "Query.share"],
        FilesGraph.endpointName: ["File": "Query.file"],
        MCPServersGraph.endpointName: ["MCPServer": "Query.mcpServer"],
        SnapshotsGraph.endpointName: ["Snapshot": "Query.snapshot"],
    ]

    /// The field of an object that needs no read.
    static let idField = "id"

    /// Gives the endpoint that the gate reads for a mutation document of one
    /// group: the endpoint, with the marks of the objects that its mutations
    /// return.
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint of the group.
    ///   - group: The name of the group.
    ///   - schema: The schema of the package of the group.
    /// - Returns: The endpoint for the gate. An endpoint of a group with no
    ///   such object, and an endpoint with no marks, stay as they are: the
    ///   gate refuses each mutation of an endpoint with no marks.
    /// - Throws: `INTERNAL` when the schema does not have a type of
    ///   ``queries``, or the marks name no read for its query: the gate fails
    ///   closed. The error of a type whose fields do not build.
    static func gating(
        _ endpoint: any GraphQLEndpoint, of group: String, schema: GraphQLSchema
    ) throws -> any GraphQLEndpoint {
        let marks = endpoint.fieldMarks
        guard let types = queries[group], !marks.isNone else {
            return endpoint
        }
        var table = Dictionary(
            uniqueKeysWithValues: marks.coordinates.compactMap { coordinate in
                marks[coordinate].map { mark in (coordinate, mark) }
            })
        for (typeName, query) in types {
            guard let type = schema.getType(name: typeName) as? GraphQLObjectType,
                let reads = marks[query]?.operations, !reads.isEmpty
            else {
                throw GraphQLToolkitError.internalFailure(
                    detail: "The group \(group) has no type \(typeName), or its marks name no read for \(query).")
            }
            for field in try type.fields().keys where field != idField {
                let coordinate = "\(typeName).\(field)"
                table[coordinate] = mark(table[coordinate], adding: reads)
            }
        }
        return MutationGateEndpoint(base: endpoint, fieldMarks: GraphQLFieldMarks(table))
    }

    /// Gives the mark of a field with some reads after its own operations,
    /// each operation one time. The first operation stays first, because the
    /// gate writes the arguments in its names. Each other part of the mark of
    /// the field stays.
    ///
    /// - Parameters:
    ///   - mark: The mark of the field, or `nil` for a field with none.
    ///   - reads: The reads of the object of the field.
    /// - Returns: The mark.
    private static func mark(_ mark: GraphQLFieldMark?, adding reads: [GraphQLFieldOperation]) -> GraphQLFieldMark {
        guard let mark else {
            return .query(operations: reads, isOperationField: false)
        }
        let added = reads.filter { read in !mark.operations.contains { $0.op == read.op } }
        return GraphQLFieldMark(
            externalViewer: mark.externalViewer, operations: mark.operations + added, parentOnly: mark.parentOnly,
            personOnly: mark.personOnly, isOperationField: false, selections: mark.selections,
            identityKeys: mark.identityKeys, childRunCorrection: mark.childRunCorrection,
            personOnlyCorrection: mark.personOnlyCorrection)
    }
}

/// An endpoint with other marks, which the gate reads. Each other value, and
/// each run, are those of the endpoint of the group.
struct MutationGateEndpoint: GraphQLEndpoint {
    /// The endpoint of the group.
    let base: any GraphQLEndpoint

    /// The marks that the gate reads.
    let fieldMarks: GraphQLFieldMarks

    /// The name of the endpoint.
    var name: String { base.name }

    /// The version of the schema.
    var version: String { base.version }

    /// The scope of the endpoint.
    var scope: GraphQLEndpointScope { base.scope }

    /// The schema in SDL.
    var schema: String { base.schema }

    /// The schema that runs the documents.
    var executableSchema: GraphQLSchema? { base.executableSchema }

    /// The name hints of the endpoint.
    var nameHints: [String: String] { base.nameHints }

    /// Runs a document on the endpoint of the group.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    /// - Returns: The response.
    /// - Throws: The error of the endpoint.
    func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await base.execute(query: query, variables: variables, operationName: operationName, viewer: viewer)
    }

    /// Starts a subscription on the endpoint of the group.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    /// - Returns: The responses.
    /// - Throws: The error of the endpoint.
    func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await base.subscribe(query: query, variables: variables, operationName: operationName, viewer: viewer)
    }
}
