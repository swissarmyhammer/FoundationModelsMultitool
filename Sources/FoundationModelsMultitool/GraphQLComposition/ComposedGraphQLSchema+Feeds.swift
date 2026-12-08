// The feeds of the composed schema (M3 of the unified namespace; Extras
// SHARED-SURFACES, "The unified namespace", part 7, "Change feeds").
//
// A subscription has exactly one root field, so a feed is a root field of
// `Subscription`, not a field of a group: `<group>Changed(after:)` delegates
// to the package feed that `GraphQLCatalogGroup.Standard.changes` names, and
// an extra feed `<group><Feed>` delegates to the package feed `<feed>`.
//
// The package subscription gives its one root field the name of the composed
// field, so each event of the package is already in the form of the composed
// document: the composer adds only the rewrites of the composed document.

import FoundationModelsExtras
import GraphQL

extension ComposedGraphQLSchema {
    /// Starts one subscription document on the composed schema: one feed of one group.
    ///
    /// The name rewrite runs first, the same as for
    /// ``execute(query:variables:operationName:viewer:session:formattedWith:)``.
    /// A document that does not parse or validate, or that is not a subscription, gives a stream of one response
    /// with the errors, and the stream then ends. Each response has the rewrites of the name rewrite, then the
    /// rewrites of the package, in `extensions.rewrites`, and each other `extensions` key of the package under
    /// `extensions.groups.<group>.<key>`. A response of a subscription has no `extensions.warnings`.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself. The package
    ///     subscription runs with it.
    ///   - session: The session of the call, or `nil`. The endpoint resolver of the group gets it.
    ///   - formatting: The formatting of the JSON text. Slashes are never escaped.
    /// - Returns: The response of each event, in the order of the events.
    /// - Throws: A fault that is not a GraphQL error, for example a fault of the package endpoint.
    public func subscribe(
        query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer?,
        session: String?, formattedWith formatting: GraphQLJSONEncoder.OutputFormatting = []
    ) async throws -> AsyncThrowingStream<String, Error> {
        let rewritten: RewrittenDocument
        let document: Document
        do {
            rewritten = try DocumentRewriter(for: schema, rules: nameRules)
                .rewrittenDocument(from: query, variables: variables, operationName: operationName)
            document = try parse(source: rewritten.text)
        } catch let error as GraphQLError {
            return .oneResponse(
                try GraphQLResponse(result: GraphQLResult(errors: [error.codedAsParseFailure()]))
                    .json(formattedWith: formatting))
        }
        let refusal = { (errors: [GraphQLError]) throws -> AsyncThrowingStream<String, Error> in
            .oneResponse(
                try GraphQLResponse(
                    result: rewritten.codedCallerResult(from: GraphQLResult(errors: errors)),
                    rewrites: rewritten.rewrites
                ).json(formattedWith: formatting))
        }
        let errors = rewritten.ties.isEmpty ? validate(schema: schema, ast: document) : rewritten.ties
        guard errors.isEmpty else {
            return try refusal(errors)
        }
        guard let feed = feed(of: document, operationName: operationName) else {
            return try refusal([GraphQLError(message: Self.notAFeedMessage)])
        }
        let packageDocument = try PackageDocumentWriter(
            schema: schema, fragments: document.fragmentsByName, asksTypenameOfAbstractTypes: false
        ).feedDocument(
            of: feed.field, packageField: feed.packageField, operation: feed.operation,
            variables: rewritten.variables)
        let events = try await feed.group.endpoint(session).subscribe(
            query: packageDocument.text, variables: packageDocument.variables, operationName: nil, viewer: viewer)
        return .mapping(events) { json in
            let response = try PackageResponse(json: json)
            return try GraphQLResponse(
                result: GraphQLResult(data: response.data, errors: response.errors(under: [])),
                rewrites: rewritten.rewrites + response.rewrites,
                extensions: PackageResponse.groupsExtension(of: [(feed.group.name, response.extensions)])
            ).json(formattedWith: formatting)
        }
    }

    /// The message of the error of a document that names no feed of a group: a query, a mutation, or a
    /// subscription whose operation the document does not have.
    static let notAFeedMessage =
        "The document is not a subscription to a feed. Send a subscription with one feed, for example "
        + "subscription { notesChanged(after: null) { cursor } }."

    /// One feed of a composed subscription document.
    private struct Feed {
        /// The subscription operation.
        let operation: OperationDefinition

        /// The one root field of the operation.
        let field: Field

        /// The group of the feed.
        let group: GraphQLCatalogGroup

        /// The root field of `Subscription` of the package.
        let packageField: String
    }

    /// Gives the feed of a valid subscription document.
    ///
    /// - Parameters:
    ///   - document: The parsed document, valid for the composed schema.
    ///   - operationName: The operation to run, or `nil` when the document has one operation.
    /// - Returns: The feed, or `nil` when the operation is not a subscription of a feed of a group.
    private func feed(of document: Document, operationName: String?) -> Feed? {
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let operation =
            operationName.map { name in operations.first { operation in operation.name?.value == name } }
            ?? (operations.count == 1 ? operations.first : nil)
        guard let operation, operation.operation == .subscription,
            let field = Self.rootFields(of: operation.selectionSet, fragments: document.fragmentsByName).first,
            let route = groups.lazy.compactMap({ group in group.feeds[field.name.value].map { (group, $0) } }).first
        else {
            return nil
        }
        return Feed(operation: operation, field: field, group: route.0, packageField: route.1)
    }

    /// Gives the fields of a selection set, also in its fragments.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - fragments: The fragment definitions of the document, by name.
    /// - Returns: The fields, in the order of the document.
    private static func rootFields(of selectionSet: SelectionSet, fragments: [String: FragmentDefinition]) -> [Field] {
        selectionSet.selections.flatMap { selection -> [Field] in
            switch selection {
            case let field as Field: [field]
            case let fragment as InlineFragment: rootFields(of: fragment.selectionSet, fragments: fragments)
            case let spread as FragmentSpread:
                fragments[spread.name.value].map { fragment in
                    rootFields(of: fragment.selectionSet, fragments: fragments)
                } ?? []
            default: []
            }
        }
    }
}

extension Document {
    /// The fragment definitions of the document, by name.
    var fragmentsByName: [String: FragmentDefinition] {
        Dictionary(
            definitions.compactMap { definition in definition as? FragmentDefinition }
                .map { fragment in (fragment.name.value, fragment) }
        ) { first, _ in first }
    }
}

extension AsyncThrowingStream where Element == String, Failure == Error {
    /// Gives a stream of one response that then ends: the response of a subscription that cannot start.
    ///
    /// It repeats the internal `AsyncThrowingStream.single(_:)` of Extras `GraphQLRun.swift`, which is not public.
    /// When Extras makes it public, this function goes.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The stream.
    static func oneResponse(_ response: String) -> Self {
        AsyncThrowingStream { continuation in
            continuation.yield(response)
            continuation.finish()
        }
    }

    /// Gives a stream that changes each response of another stream. It ends when the other stream ends, and it
    /// stops reading the other stream when the reader of this stream stops.
    ///
    /// It repeats the internal `AsyncThrowingStream.encoding(_:with:)` of Extras `GraphQLRun.swift`, which is not
    /// public. When Extras makes it public, this function goes.
    ///
    /// - Parameters:
    ///   - responses: The other stream.
    ///   - change: Gives the changed response of one response.
    /// - Returns: The stream.
    static func mapping(
        _ responses: AsyncThrowingStream<String, Error>, with change: @escaping @Sendable (String) throws -> String
    ) -> Self {
        AsyncThrowingStream { continuation in
            let reader = Task {
                do {
                    for try await response in responses {
                        continuation.yield(try change(response))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
    }
}
