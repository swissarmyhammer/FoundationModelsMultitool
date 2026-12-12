import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

/// The parts of one GraphQL response of an endpoint that a test reads: the
/// `data` object, and the code, the message and the correction of each error.
struct GraphQLReply {

    /// Runs one GraphQL document on an endpoint and reads the response.
    ///
    /// Each GraphQL endpoint test runs its documents through this one helper.
    /// A mutation of the agent (no viewer) runs as the root model
    /// (``asRootModel(viewer:_:)``): in the `ToolContext` that is bound, or
    /// else in the context of a new root session. A mutation with no viewer
    /// and no `ToolContext` has no known origin (``runAsUnknownCaller(_:on:)``).
    /// A query runs as it is, because the origin rule refuses only a change.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - viewer: The client of the call, or `nil` for the agent of the
    ///     session itself.
    ///   - endpoint: The endpoint that runs the document.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws, or an error when the response is
    ///   not a JSON object.
    static func run(
        _ document: String, variables: [String: Map] = [:], viewer: GraphQLViewer? = nil,
        on endpoint: some GraphQLEndpoint
    ) async throws -> GraphQLReply {
        let call = {
            try GraphQLReply(
                json: await endpoint.execute(query: document, variables: variables, operationName: nil, viewer: viewer))
        }
        return try await isMutation(document) ? asRootModel(viewer: viewer, call) : call()
    }

    /// Tells if a document has a mutation operation.
    ///
    /// - Parameter document: The GraphQL document.
    /// - Returns: `true` for a document with a mutation, and `false` for a
    ///   document with none or one that does not parse.
    private static func isMutation(_ document: String) -> Bool {
        let definitions = (try? parse(source: Source(body: document)))?.definitions ?? []
        return definitions.contains { definition in (definition as? OperationDefinition)?.operation == .mutation }
    }

    /// Runs one GraphQL document on an endpoint as an unknown caller: with no
    /// viewer and no `ToolContext`.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - endpoint: The endpoint that runs the document.
    /// - Returns: The response.
    /// - Throws: What the endpoint throws, or an error when the response is
    ///   not a JSON object.
    static func runAsUnknownCaller(_ document: String, on endpoint: some GraphQLEndpoint) async throws -> GraphQLReply {
        try GraphQLReply(json: await endpoint.execute(query: document, variables: [:], operationName: nil, viewer: nil))
    }

    /// Reads the newest cursor of an endpoint from the root query `cursor`.
    ///
    /// Each GraphQL endpoint test reads a cursor through this one helper.
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint that gives the cursor.
    ///   - viewer: The client of the call, or `nil` for the agent of the
    ///     session itself.
    /// - Returns: The cursor.
    /// - Throws: What the endpoint throws, or an error when the response has
    ///   no cursor.
    static func cursor(of endpoint: some GraphQLEndpoint, viewer: GraphQLViewer? = nil) async throws -> String {
        try #require(try await run("{ cursor }", viewer: viewer, on: endpoint).data?["cursor"] as? String)
    }

    /// The `data` object, or `nil` when the response has none.
    let data: [String: Any]?

    /// The code of each error, in order.
    let codes: [String]

    /// The message of each error, in order.
    let messages: [String]

    /// The `extensions.correction` of each error that has one, in order: the
    /// correction of a wrong name (`GraphQLNameCorrection` of Extras).
    let corrections: [String]

    /// Reads a response.
    ///
    /// - Parameter json: The JSON text of the response.
    /// - Throws: An error when the text is not a JSON object.
    init(json: String) throws {
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        data = object["data"] as? [String: Any]
        let errors = object["errors"] as? [[String: Any]] ?? []
        codes = errors.compactMap { error in (error["extensions"] as? [String: Any])?["code"] as? String }
        messages = errors.compactMap { error in error["message"] as? String }
        corrections = errors.compactMap { error in (error["extensions"] as? [String: Any])?["correction"] as? String }
    }

    /// The list of objects at `key` of `data`.
    ///
    /// - Parameter key: The response key.
    /// - Returns: The objects.
    /// - Throws: An error when `data` has no list of objects at `key`.
    func list(_ key: String) throws -> [[String: Any]] {
        try #require(data?[key] as? [[String: Any]])
    }

    /// The object at `key` of `data`.
    ///
    /// - Parameter key: The response key.
    /// - Returns: The object.
    /// - Throws: An error when `data` has no object at `key`.
    func object(_ key: String) throws -> [String: Any] {
        try #require(data?[key] as? [String: Any])
    }

    /// Tells if `data` holds `null` at `key`.
    ///
    /// - Parameter key: The response key.
    /// - Returns: `true` for a `null` value.
    func isNull(_ key: String) -> Bool {
        data?[key] is NSNull
    }

    /// The code of the error of a document that fails validation, for
    /// example a document with a wrong name.
    static let validationFailedCode = GraphQLToolkitError.graphQLValidationFailed(detail: "").code

    /// Tells if the response refuses a wrong name of the document with a
    /// correction that names a real name: each error has the code
    /// ``validationFailedCode``, and a correction gives `name` in its
    /// "Did you mean" sentence or in its list of the real names. A document is
    /// strict, so the endpoint does not rewrite the wrong name.
    ///
    /// - Parameter name: The real name that the correction gives.
    /// - Returns: `true` for such a refusal.
    func refusesWrongName(correctingTo name: String) -> Bool {
        !codes.isEmpty && codes.allSatisfy { code in code == Self.validationFailedCode }
            && corrections.contains { correction in Self.names(in: correction).contains(name) }
    }

    /// Gives the real names that a correction gives: each quoted name of its
    /// "Did you mean" sentence, and each name of its lists of the real names
    /// ("The fields of Note are: id, title."). The wrong name of the
    /// statement ("Note has no field "titel".") is not in the result.
    ///
    /// - Parameter correction: The `extensions.correction` of an error.
    /// - Returns: The real names, in the order of the text.
    static func names(in correction: String) -> [String] {
        let suggested = correction.matches(of: /Did you mean ([^?]+)\?/).flatMap { match in
            match.output.1.matches(of: /"([^"]+)"/).map { String($0.output.1) }
        }
        let listed = correction.matches(of: /are: ([^.]*)\./).flatMap { match in
            match.output.1.components(separatedBy: ", ")
        }
        return suggested + listed
    }
}
