// `MutationReturnReadsTests` — the marks that the gate reads for a mutation
// (card ^xybq31d): they fail closed, and they keep each part of a mark that a
// field has.

import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the marks of the objects that a mutation returns.
@Suite("MutationReturnReadsTests", .ownsTemporaryDirectories)
struct MutationReturnReadsTests {
    /// The query whose operations read a file.
    private static let fileQuery = "Query.file"

    /// A field of a file.
    private static let fileField = "File.size"

    /// The marks of an endpoint, as a table.
    ///
    /// - Parameter endpoint: The endpoint.
    /// - Returns: The mark of each coordinate.
    private static func table(of endpoint: any GraphQLEndpoint) -> [String: GraphQLFieldMark] {
        let marks = endpoint.fieldMarks
        return Dictionary(
            uniqueKeysWithValues: marks.coordinates.compactMap { coordinate in
                marks[coordinate].map { mark in (coordinate, mark) }
            })
    }

    /// The marks that the gate reads for a mutation of the group `files`,
    /// from the endpoint of the files with a changed table.
    ///
    /// - Parameter change: Changes the table of the marks of the endpoint.
    /// - Returns: The marks of the gate.
    /// - Throws: The refusal of ``MutationReturnReads``.
    private static func gateMarks(changing change: (inout [String: GraphQLFieldMark]) -> Void) throws
        -> GraphQLFieldMarks
    {
        let graph = FilesGraphTests.Setup().graph
        var marks = table(of: graph)
        change(&marks)
        let endpoint = MutationGateEndpoint(base: graph, fieldMarks: GraphQLFieldMarks(marks))
        return try MutationReturnReads.gating(
            endpoint, of: graph.name, schema: try buildSchema(source: graph.schema)
        ).fieldMarks
    }

    @Test("the gate refuses a mutation of a group whose marks name no read of an object")
    func aMissingReadIsRefused() {
        #expect(throws: GraphQLToolkitError.self) {
            _ = try Self.gateMarks { marks in marks[Self.fileQuery] = nil }
        }
    }

    @Test("a field with a mark keeps who can select it, and gets the read of its object")
    func aMarkKeepsItsViewer() throws {
        let marks = try Self.gateMarks { marks in
            marks[Self.fileField] = GraphQLFieldMark(
                externalViewer: false, operations: [], parentOnly: false, personOnly: false)
        }

        let mark = try #require(marks[Self.fileField])
        #expect(!mark.externalViewer)
        #expect(mark.operations.map(\.op) == ["list files"])
    }
}
