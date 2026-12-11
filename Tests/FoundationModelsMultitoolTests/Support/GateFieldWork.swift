// `GateFieldWork` — the operations that `GraphQLGate` gives the check for the
// one root field of a document. The suites of the input-dependent marks
// (`MCPServersUpdateMarksTests`, `SessionsUpdateMarksTests`) use it.
//
// The gate reads the schema and the marks of the endpoint and runs no field.

import Foundation
import FoundationModelsExtras
import Testing

extension GraphQLFieldWork {
    /// Each argument that a rule on this field reads, as one JSON object with the keys sorted: the arguments of the
    /// root field, with the arguments of the field over them. For a root field the two are equal.
    ///
    /// A test of a leak must not use it: a field argument can hide a root argument of the same name. Such a test
    /// reads ``argumentTexts``.
    var mergedArgumentsJSON: String {
        let objects = argumentTexts.reversed().map { text in
            (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
        }
        let merged = objects.reduce(into: [String: Any]()) { all, object in
            all.merge(object) { _, over in over }
        }
        let data = try? JSONSerialization.data(withJSONObject: merged, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// The two argument texts that a rule reads: of the field, then of the root field.
    var argumentTexts: [String] {
        [fieldArgumentsJSON, rootArgumentsJSON]
    }

    /// The two argument texts as objects, apart: of the field, then of the root field. A text that is not a JSON
    /// object gives an empty object.
    var argumentObjects: [[String: Any]] {
        argumentTexts.map { text in (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:] }
    }
}

/// The work that the gate gives the check for a document.
enum GateFieldWork {
    /// Gives the operations that the gate gives the check for the one root
    /// field of a document.
    ///
    /// - Parameters:
    ///   - document: The document, with one root field.
    ///   - endpoint: The endpoint.
    /// - Returns: The operations of the work of the field.
    /// - Throws: An error when the gate denies the document, or gives the
    ///   check no field.
    static func operations(of document: String, on endpoint: any GraphQLEndpoint) async throws
        -> [GraphQLFieldOperation]
    {
        let check = ComposedGraphQLPrePassTests.RecordingCheck()
        let denial = await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: endpoint, viewer: nil, checks: [check])
        try #require(denial == nil)
        return try #require(check.works.first).operations
    }
}
