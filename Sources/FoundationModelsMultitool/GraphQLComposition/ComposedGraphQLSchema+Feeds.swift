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
//
// A feed gets the same gate pre-pass as a group selection (M3b), before the
// package feed starts: the folder hook of the host, the scope of its group,
// and `GraphQLGate.check` with the path `subscription.<feed>`.

import FoundationModelsExtras
import GraphQL

extension ComposedGraphQLSchema {
    /// Starts one subscription document on the composed schema: one feed of one group.
    ///
    /// The name rewrite runs first, the same as for
    /// ``execute(query:variables:operationName:viewer:session:gate:formattedWith:)``.
    /// A document that does not parse or validate, or that is not a subscription, gives a stream of one response
    /// with the errors, and the stream then ends. Each response has the rewrites of the name rewrite, then the
    /// rewrites of the package, in `extensions.rewrites`, and each other `extensions` key of the package under
    /// `extensions.groups.<response key>.<key>`. Each response has the warnings of the name rewrite, then the
    /// warnings of the package, each message after "In the group `<group>`: ", in `extensions.warnings`.
    ///
    /// Before the package feed starts, the gate pre-pass runs the folder hook of the host for a call with a session,
    /// then checks the scope of the group of the feed, then runs `GraphQLGate.check` on the package document with the
    /// path `subscription.<feed>`, for example `subscription.notesChanged`. A denial gives a stream of one response
    /// with the error, and no package feed starts.
    ///
    /// A document or a variable value over a limit of the package, as for a call, gives a stream of one response with
    /// `DOCUMENT_LIMIT`, before any parse.
    ///
    /// A call with no viewer, or with an `.external` viewer, that gives a secret value of an MCP server gets a stream
    /// of one response with `SECRET_VALUE_REFUSED`, and no package feed starts.
    ///
    /// A subscription after ``close()`` gives a stream of one response with an error with the code
    /// ``ComposedGraphQLEndpointClosed/closedCode``, and no package feed starts.
    ///
    /// A `CodedError` that ends the package feed, for example the `RESYNC_REQUIRED` of a `ChangeLog`, gives one last
    /// response with that error and its code, and the stream then ends with no error. Each other error of the package
    /// feed ends the stream with that error (`AsyncThrowingStream.encoding(_:with:errorResponse:)` of Extras).
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself. The package
    ///     subscription runs with it.
    ///   - session: The session of the call, or `nil`. The endpoint resolver of the group gets it.
    ///   - gate: The gate of the call, which the pre-pass reads. The default has no check, no child run, no limit on
    ///     the groups and no folder hook.
    ///   - formatting: The formatting of the JSON text. Slashes are never escaped.
    /// - Returns: The response of each event, in the order of the events.
    /// - Throws: A fault that is not a GraphQL error, for example a fault of the package endpoint.
    public func subscribe(
        query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer?,
        session: String?, gate: ComposedGraphQLGate = ComposedGraphQLGate(),
        formattedWith formatting: GraphQLJSONEncoder.OutputFormatting = []
    ) async throws -> AsyncThrowingStream<String, Error> {
        if let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, rules: nameRules,
            schema: { schema })
        {
            return .single(try limit.responseJSON())
        }
        let groups: [GraphQLCatalogGroup]
        do {
            groups = try owner.openGroups()
        } catch {
            return .single(try Self.closedResponse(of: error, formattedWith: formatting))
        }
        let rules = Self.nameRules(of: groups)
        if let secretRefusal = try ModelSecretValueCheck.refusal(
            query: query, variables: variables, operationName: operationName, viewer: viewer, schema: schema,
            rules: rules)
        {
            return .single(
                try GraphQLResponse(result: GraphQLResult(errors: [GroupPrePass.responseError(of: secretRefusal)]))
                    .json(formattedWith: formatting))
        }
        let rewritten: RewrittenDocument
        let document: Document
        do {
            rewritten = try GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: query, variables: variables,
                operationName: operationName)
            document = try GraphQLDocumentLimits.parse(trusted: rewritten.text)
        } catch let refused as FoundationModelsExtras.GraphQLDocumentRefusal {
            // The rewrite of Extras refuses a document past its ceilings, or with a name that selects no one
            // definition, with a code of its own. No group runs.
            return .single(
                try GraphQLResponse(result: GraphQLResult(errors: [GroupPrePass.responseError(of: refused)]))
                    .json(formattedWith: formatting))
        } catch let error as GraphQLError {
            return .single(
                try GraphQLResponse(result: GraphQLResult(errors: [error.codedAsParseFailure()]))
                    .json(formattedWith: formatting))
        }
        let errorResponse: @Sendable ([GraphQLError]) throws -> String = { errors in
            try GraphQLResponse(
                result: rewritten.codedCallerResult(from: GraphQLResult(errors: errors)),
                rewrites: rewritten.rewrites
            ).json(formattedWith: formatting)
        }
        let refusal = { (errors: [GraphQLError]) throws -> AsyncThrowingStream<String, Error> in
            .single(try errorResponse(errors))
        }
        let errors = rewritten.ties.isEmpty ? validate(schema: schema, ast: document) : rewritten.ties
        guard errors.isEmpty else {
            return try refusal(errors)
        }
        if let conflict = ResponseKeyConflict.first(in: document, on: schema) {
            return try refusal([GroupPrePass.responseError(of: conflict)])
        }
        guard
            let feed = Self.feed(
                of: document, operationName: operationName, variables: rewritten.variables, groups: groups)
        else {
            return try refusal([GraphQLError(message: Self.notAFeedMessage)])
        }
        // The gate reads the variables of the package document, so they have each default that the engine uses.
        let packageDocument = try PackageDocumentWriter(
            schema: schema, fragments: document.fragmentsByName, typenameAlias: nil
        ).feedDocument(
            of: feed.field, packageField: feed.packageField, operation: feed.operation,
            variables: GraphQLGateVerdictCheck.withDefaults(rewritten.variables, of: feed.operation))
        let plan = GroupSelectionPlan(
            feedUnderKey: feed.responseKey, named: feed.field.name.value, of: feed.group, document: packageDocument)
        let delegation: GroupDelegation?
        do {
            let prePass = GroupPrePass(
                viewer: viewer, session: session, gate: gate, packageSchemas: packageSchemas)
            delegation = try await prePass.delegations(of: [plan])[feed.responseKey]
        } catch let denial as any CodedError {
            return try refusal([GroupPrePass.responseError(of: denial)])
        }
        guard case .package(let checkedDocument, let endpoint, _)? = delegation else {
            throw GraphQLToolkitError.internalFailure(
                detail: "The gate pre-pass did not check the feed \(feed.responseKey).")
        }
        let events = try await endpoint.subscribe(
            query: checkedDocument.text, variables: checkedDocument.variables, operationName: nil, viewer: viewer)
        // The labels and no trailing closure: with a trailing closure, Swift 6.4.2 picks the form of Extras that
        // takes a stream of `GraphQLResult`, and the stream here is a stream of package JSON text.
        let groupName = feed.group.name
        let responseKey = feed.responseKey
        return .encoding(
            events,
            with: { json in
                let response = try PackageResponse(json: json)
                return try GraphQLResponse(
                    result: GraphQLResult(data: response.data, errors: response.errors(under: [])),
                    rewrites: rewritten.rewrites + response.rewrites,
                    warnings: rewritten.warnings + response.warnings(inGroup: groupName),
                    extensions: PackageResponse.groupsExtension(of: [(responseKey, response.extensions)])
                ).json(formattedWith: formatting)
            },
            errorResponse: { codedError in
                try errorResponse([GraphQLError(message: codedError.message, originalError: codedError)])
            })
    }

    /// The message of the error of a document that is not a subscription to EXACTLY one feed of a group: a query,
    /// a mutation, a subscription whose operation the document does not have, or a subscription with no feed or
    /// two feeds after `@skip` and `@include`. The GraphQL engine does not check the one root field of a
    /// subscription, so the composer checks it.
    static let notAFeedMessage =
        "The document is not a subscription to exactly one feed. Send a subscription with one feed, for example "
        + "subscription { notesChanged(after: null) { cursor } }."

    /// The name of the directive that leaves a selection out when its argument `if` is true.
    fileprivate static let skipDirectiveName = "skip"

    /// The name of the directive that keeps a selection only when its argument `if` is true.
    fileprivate static let includeDirectiveName = "include"

    /// The name of the argument of `@skip` and `@include`.
    fileprivate static let conditionArgumentName = "if"

    /// One feed of a composed subscription document.
    private struct Feed {
        /// The subscription operation.
        let operation: OperationDefinition

        /// The one root field of the operation.
        let field: Field

        /// The response key of the field: its alias, or its name.
        var responseKey: String {
            field.alias?.value ?? field.name.value
        }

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
    ///   - variables: The values of the variables of the document, for `@skip` and `@include`.
    ///   - groups: The groups of the call.
    /// - Returns: The feed, or `nil` when the operation is not a subscription of exactly one feed of a group.
    private static func feed(
        of document: Document, operationName: String?, variables: [String: Map], groups: [GraphQLCatalogGroup]
    ) -> Feed? {
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let operation =
            operationName.map { name in operations.first { operation in operation.name?.value == name } }
            ?? (operations.count == 1 ? operations.first : nil)
        guard let operation, operation.operation == .subscription else {
            return nil
        }
        let condition = Condition(variables: variables, definitions: operation.variableDefinitions)
        var walk = RootFieldWalk(fragments: document.fragmentsByName, condition: condition)
        let fields = walk.fields(of: operation.selectionSet)
        guard fields.count == 1, let field = fields.first,
            let route = groups.lazy.compactMap({ group in group.feeds[field.name.value].map { (group, $0) } }).first
        else {
            return nil
        }
        return Feed(operation: operation, field: field, group: route.0, packageField: route.1)
    }

    /// The walk of the root fields that `@skip` and `@include` keep, also in the fragments. It reads each fragment
    /// one time, so that a document whose fragments spread each other many times costs one read of each.
    private struct RootFieldWalk {
        /// The most fields that the walk gives: two are enough to know that a document does not have exactly one.
        private static let mostFields = 2

        /// The fragment definitions of the document, by name.
        let fragments: [String: FragmentDefinition]

        /// The values that `@skip` and `@include` read.
        let condition: Condition

        /// The fields of each fragment that the walk read.
        private var fragmentFields: [String: [Field]] = [:]

        /// Makes a walk.
        ///
        /// - Parameters:
        ///   - fragments: The fragment definitions of the document, by name. The document has no fragment cycle.
        ///   - condition: The values that `@skip` and `@include` read.
        init(fragments: [String: FragmentDefinition], condition: Condition) {
            self.fragments = fragments
            self.condition = condition
        }

        /// Gives the fields of a selection set.
        ///
        /// - Parameter selectionSet: The selection set.
        /// - Returns: The first fields, in the order of the document, at most ``mostFields``.
        mutating func fields(of selectionSet: SelectionSet) -> [Field] {
            var found: [Field] = []
            for selection in selectionSet.selections where found.count < Self.mostFields {
                found += fields(of: selection)
            }
            return Array(found.prefix(Self.mostFields))
        }

        /// Gives the fields of one selection.
        ///
        /// - Parameter selection: The selection.
        /// - Returns: The fields.
        private mutating func fields(of selection: any Selection) -> [Field] {
            switch selection {
            case let field as Field:
                return condition.keeps(field.directives) ? [field] : []
            case let fragment as InlineFragment:
                return condition.keeps(fragment.directives) ? fields(of: fragment.selectionSet) : []
            case let spread as FragmentSpread:
                return condition.keeps(spread.directives) ? fields(ofFragment: spread.name.value) : []
            default:
                return []
            }
        }

        /// Gives the fields of a fragment.
        ///
        /// - Parameter name: The name of the fragment.
        /// - Returns: The fields, or none for a name with no fragment.
        private mutating func fields(ofFragment name: String) -> [Field] {
            if let read = fragmentFields[name] {
                return read
            }
            let read = fragments[name].map { fragment in fields(of: fragment.selectionSet) } ?? []
            fragmentFields[name] = read
            return read
        }
    }

    /// The values that `@skip` and `@include` read: the variables of the call, and the default values of the
    /// definitions of the variables.
    private struct Condition {
        /// The values of the variables of the call.
        let variables: [String: Map]

        /// The definitions of the variables of the operation.
        let definitions: [VariableDefinition]

        /// Tells if some directives keep their selection: no `@skip(if: true)` and no `@include(if: false)`.
        ///
        /// - Parameter directives: The directives of the selection.
        /// - Returns: `true` when the selection stays.
        func keeps(_ directives: [Directive]) -> Bool {
            directives.allSatisfy { directive in
                let value = directive.arguments
                    .first { argument in argument.name.value == ComposedGraphQLSchema.conditionArgumentName }
                    .flatMap { argument in boolean(of: argument.value) }
                switch directive.name.value {
                case ComposedGraphQLSchema.skipDirectiveName: return value != true
                case ComposedGraphQLSchema.includeDirectiveName: return value != false
                default: return true
                }
            }
        }

        /// Gives the Boolean value of a literal or of a variable.
        ///
        /// - Parameter value: The value of the argument `if`.
        /// - Returns: The Boolean, or `nil` when the value is not a Boolean.
        private func boolean(of value: any GraphQL.Value) -> Bool? {
            switch value {
            case let literal as BooleanValue:
                return literal.value
            case let variable as Variable:
                let name = variable.name.value
                let fallback = definitions.first { definition in definition.variable.name.value == name }?
                    .defaultValue as? BooleanValue
                return variables[name]?.bool ?? fallback?.value
            default:
                return nil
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
