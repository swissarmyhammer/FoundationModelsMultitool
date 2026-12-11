// `GraphQLNameRulesGateTests` — a deny rule sees a call that writes a short
// name or an alias name.
//
// Each endpoint runs a document with the forgiving name rewrite of its own
// rules. The gate and each other reader of the document must use the same
// rules, which the endpoint declares (`GraphQLEndpoint.nameRules`). When they
// use other rules, they check another document than the endpoint runs: a
// query by an alias name then reaches no check.
//
// The cases come from the rules that each endpoint runs with and from its
// schema, so a new alias has its case with no change of this file: each alias
// of a root field, of a nested field, of an argument and of an input field,
// written plainly and in fragments. Each test of the aliases also states what
// its cases cover, so that it cannot pass with no case. No case waits for a
// time.

import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the rules of the checks on a call with an alias name.
@Suite("GraphQLNameRulesGateTests", .ownsTemporaryDirectories)
struct GraphQLNameRulesGateTests {
    /// A group of the package.
    typealias Group = GraphQLFieldMarksCoverageTests.Group

    /// The code of the deny rule of a case.
    private static let deniedCode = "RULE_DENIED"

    /// The session of each call on the composed endpoint.
    private static let session = "s"

    /// The rules with which the endpoint of a group runs a document.
    ///
    /// - Parameter group: The group.
    /// - Returns: The rules.
    static func executionRules(of group: Group) -> GraphQLNameRules {
        switch group {
        case .sessions: SessionsGraph.rules
        case .mcpServers: MCPServersGraph.rules
        case .files: FilesGraph.rules
        case .snapshots: SnapshotsGraph.rules
        case .git: GitGraph.rules
        case .environment: EnvironmentGraph().nameRules
        }
    }

    /// No rules of a group have a root container, so the rewrite adds no response key of its own, and no prefix of
    /// a response key is reserved. A group that gets a container must also refuse a document whose key starts with
    /// its prefix.
    @Test("no group has a root container, whose response key prefix a caller could write", arguments: Group.allCases)
    func noGroupHasARootContainer(_ group: Group) {
        #expect(Self.executionRules(of: group).rootContainer == nil)
    }

    /// The place of the alias name in a case.
    enum Place: String, Sendable, CaseIterable {
        /// A field of a root type.
        case rootField

        /// A field below a root field.
        case nestedField

        /// An argument of a field.
        case argument

        /// A field of an input object that the document writes.
        case inputField

        /// A field of an input object that a variable gives.
        case inputVariable
    }

    /// One call with an alias name, and the same call with the canonical name.
    struct AliasCase: CustomStringConvertible {
        /// The place of the alias name.
        let place: Place

        /// The kind of the operation of the documents.
        let operation: OperationType

        /// The name in the schema that the alias stands for, for example `Query.files` or `File.text`.
        let target: String

        /// The alias name.
        let alias: String

        /// The field of the work that a rule about the alias reads: the root field, or the coordinate of a nested
        /// field.
        let ruleField: String

        /// The root field with the canonical name, with its arguments and its selection.
        let canonical: RootText

        /// The root field with the alias name.
        let aliased: RootText

        /// The place, the name in the schema and the alias, with no word about the fragments.
        var name: String { "\(place.rawValue) \(target) as `\(alias)`" }

        /// The name of the case in a failure.
        var description: String { canonical.isFragmented ? "\(name) in fragments" : name }
    }

    /// One root field as a document writes it.
    struct RootText {
        /// The name of the fragment of a document with fragments.
        private static let fragment = "Selected"

        /// The canonical name of the root field.
        let root: String

        /// The root type of the field.
        let rootType: String

        /// The name that the document writes.
        let written: String

        /// The text after the name: the arguments and the selection.
        let rest: String

        /// `true` when the root field is in a named fragment, and each field below it in an inline fragment.
        let isFragmented: Bool

        /// The definitions of the variables, for example `($v: AddFileInput!)`, or the empty text.
        var definitions = ""

        /// The values of the variables.
        var variables: [String: Map] = [:]

        /// The document that runs the field on the endpoint of the package.
        ///
        /// - Parameter operation: The kind of the operation.
        /// - Returns: The document.
        func document(_ operation: OperationType) -> String {
            document(operation, selecting: written + rest, on: rootType) { selection in selection }
        }

        /// A document that selects a field, directly or through a named fragment.
        ///
        /// - Parameters:
        ///   - operation: The kind of the operation.
        ///   - field: The text of the field.
        ///   - type: The type that has the field.
        ///   - wrapped: Puts the selection of the field below the fields above it.
        /// - Returns: The document.
        func document(
            _ operation: OperationType, selecting field: String, on type: String, wrapped: (String) -> String
        ) -> String {
            let head = "\(operation.rawValue)\(definitions) { "
            guard isFragmented else {
                return head + wrapped(field) + " }"
            }
            return head + wrapped("...\(Self.fragment)") + " } fragment \(Self.fragment) on \(type) { \(field) }"
        }
    }

    // MARK: - The cases

    /// The alias cases of one schema.
    struct Cases {
        /// The cases that the rewrite of the endpoint reads as their canonical call.
        var accepted: [AliasCase] = []

        /// The name of each declared alias that the rewrite does not read so, each one time, sorted.
        var rejected: [String] = []
    }

    /// Makes the cases of one schema from the rules that run its documents.
    private struct CaseMaker {
        /// The schema of the documents.
        let schema: GraphQLSchema

        /// The rules that run the documents.
        let rules: GraphQLNameRules

        /// One field on the path from a root type to a field.
        private struct Step {
            /// The type that has the field.
            let type: GraphQLObjectType

            /// The name of the field.
            let name: String

            /// The field.
            let field: GraphQLField
        }

        /// One alias of an input field, with the literal of the argument that holds it.
        private struct InputAlias {
            /// The input field, with the coordinate of the field whose argument holds it.
            let target: String

            /// The alias name.
            let alias: String

            /// The literal with the canonical name.
            let canonical: String

            /// The literal with the alias name.
            let aliased: String
        }

        /// The root types with their operation.
        private var roots: [(OperationType, GraphQLObjectType)] {
            [(.query, schema.queryType), (.mutation, schema.mutationType), (.subscription, schema.subscriptionType)]
                .compactMap { operation, type in type.map { (operation, $0) } }
        }

        /// Gives each alias case of the schema. Each operation has its own cases, so a field below the result of a
        /// mutation has them too.
        ///
        /// - Returns: The cases.
        /// - Throws: The error of a type whose fields do not build.
        func cases() async throws -> Cases {
            var all: [AliasCase] = []
            for (operation, root) in roots {
                var reached: Set<String> = []
                var queue: [[Step]] = try root.fields().sorted { $0.key < $1.key }.map { name, field in
                    [Step(type: root, name: name, field: field)]
                }
                while !queue.isEmpty {
                    let path = queue.removeFirst()
                    let step = path[path.count - 1]
                    // Each field of each type has its cases one time, on the first path that reaches it.
                    guard reached.insert("\(step.type.name).\(step.name)").inserted else {
                        continue
                    }
                    for isFragmented in [false, true] {
                        all += try cases(on: path, operation: operation, isFragmented: isFragmented)
                    }
                    if let object = getNamedType(type: step.field.type) as? GraphQLObjectType {
                        queue += try object.fields().sorted { $0.key < $1.key }.map { name, field in
                            path + [Step(type: object, name: name, field: field)]
                        }
                    }
                }
            }
            var cases = Cases()
            var rejected: Set<String> = []
            for aliasCase in all {
                if await isAccepted(aliasCase) {
                    cases.accepted.append(aliasCase)
                } else {
                    rejected.insert(aliasCase.name)
                }
            }
            cases.rejected = rejected.sorted()
            return cases
        }

        /// Gives the cases of the last field of a path: its name, its arguments and its input fields.
        ///
        /// - Parameters:
        ///   - path: The fields from a root type to the field.
        ///   - operation: The kind of the operation.
        ///   - isFragmented: `true` for documents with fragments.
        /// - Returns: The cases.
        /// - Throws: The error of a type whose fields do not build.
        private func cases(on path: [Step], operation: OperationType, isFragmented: Bool) throws -> [AliasCase] {
            let step = path[path.count - 1]
            let coordinate = "\(step.type.name).\(step.name)"
            let ruleField = path.count == 1 ? step.name : coordinate
            func aliasCase(
                _ place: Place, _ target: String, _ alias: String, _ canonical: RootText, _ aliased: RootText
            ) -> AliasCase {
                AliasCase(
                    place: place, operation: operation, target: target, alias: alias, ruleField: ruleField,
                    canonical: canonical, aliased: aliased)
            }
            func written(name: String? = nil, arguments: [String: (name: String, value: String)] = [:]) throws
                -> RootText
            {
                try text(of: path, name: name, arguments: arguments, isFragmented: isFragmented)
            }
            let canonical = try written()
            var cases = try rules.aliases.aliases(of: step.name, in: .selection(type: step.type.name)).map { alias in
                aliasCase(
                    path.count == 1 ? .rootField : .nestedField, coordinate, alias, canonical,
                    try written(name: alias))
            }
            for (argument, definition) in step.field.args.sorted(by: { $0.key < $1.key }) {
                let value = try GraphQLFieldMarksCoverageTests.literal(of: definition.type)
                let withArgument = try written(arguments: [argument: (argument, value)])
                cases += try rules.aliases.aliases(of: argument, in: .argument(coordinate: coordinate)).map { alias in
                    aliasCase(
                        .argument, "\(coordinate)(\(argument):)", alias, withArgument,
                        try written(arguments: [argument: (alias, value)]))
                }
                for input in try inputAliases(in: definition.type, under: coordinate) {
                    let canonicalText = try written(arguments: [argument: (argument, input.canonical)])
                    let aliasedText = try written(arguments: [argument: (argument, input.aliased)])
                    cases.append(aliasCase(.inputField, input.target, input.alias, canonicalText, aliasedText))
                    // The same value, given in a variable.
                    var canonicalVariable = try written(arguments: [argument: (argument, "$v")])
                    canonicalVariable.definitions = "($v: \(definition.type))"
                    var aliasedVariable = canonicalVariable
                    canonicalVariable.variables = ["v": try self.value(of: input.canonical)]
                    aliasedVariable.variables = ["v": try self.value(of: input.aliased)]
                    cases.append(
                        aliasCase(.inputVariable, input.target, input.alias, canonicalVariable, aliasedVariable))
                }
            }
            return cases
        }

        /// Gives each alias of each field of the input object of an argument, at each depth.
        ///
        /// - Parameters:
        ///   - type: The type of the argument.
        ///   - coordinate: The coordinate of the field that has the argument.
        /// - Returns: The aliases, each with the literal of the argument.
        /// - Throws: The error of a type whose fields do not build.
        private func inputAliases(in type: any GraphQLInputType, under coordinate: String) throws -> [InputAlias] {
            if let nonNull = type as? GraphQLNonNull, let inner = nonNull.ofType as? any GraphQLInputType {
                return try inputAliases(in: inner, under: coordinate)
            }
            if let list = type as? GraphQLList, let inner = list.ofType as? any GraphQLInputType {
                return try inputAliases(in: inner, under: coordinate).map { input in
                    InputAlias(
                        target: input.target, alias: input.alias, canonical: "[\(input.canonical)]",
                        aliased: "[\(input.aliased)]")
                }
            }
            guard let object = type as? GraphQLInputObjectType else {
                return []
            }
            let fields = try object.fields()
            // The literal of the object with the required fields, and with one field under a name and a value.
            func literal(_ field: String, as key: String, value: String) throws -> String {
                let parts = try fields.filter { $0.key == field || $0.value.type is GraphQLNonNull }
                    .sorted { $0.key < $1.key }
                    .map { name, definition in
                        name == field
                            ? "\(key): \(value)"
                            : "\(name): \(try GraphQLFieldMarksCoverageTests.literal(of: definition.type))"
                    }
                return "{ \(parts.joined(separator: ", ")) }"
            }
            return try fields.keys.sorted().flatMap { name -> [InputAlias] in
                let definition = try #require(fields[name])
                let value = try GraphQLFieldMarksCoverageTests.literal(of: definition.type)
                let scope = AliasScope.inputField(type: object.name, coordinate: coordinate)
                let own = try rules.aliases.aliases(of: name, in: scope).map { alias in
                    InputAlias(
                        target: "\(object.name).\(name) of \(coordinate)", alias: alias,
                        canonical: try literal(name, as: name, value: value),
                        aliased: try literal(name, as: alias, value: value))
                }
                let below = try inputAliases(in: definition.type, under: coordinate).map { input in
                    InputAlias(
                        target: input.target, alias: input.alias,
                        canonical: try literal(name, as: name, value: input.canonical),
                        aliased: try literal(name, as: name, value: input.aliased))
                }
                return own + below
            }
        }

        /// Gives the value of a literal of a document, as a variable gives it.
        ///
        /// - Parameter literal: The literal.
        /// - Returns: The value.
        /// - Throws: The error of a literal that does not parse.
        private func value(of literal: String) throws -> Map {
            let document = try parse(source: "{ f(v: \(literal)) }")
            let operation = try #require(document.definitions.first as? OperationDefinition)
            let field = try #require(operation.selectionSet.selections.first as? Field)
            return try valueFromASTUntyped(valueAST: try #require(field.arguments.first).value)
        }

        /// Gives the root field of a path as a document writes it.
        ///
        /// - Parameters:
        ///   - path: The fields from a root type to the field of the case.
        ///   - name: The name that the document writes for the last field, or `nil` for its name.
        ///   - arguments: The name and the value that the document writes for an argument of the last field, by
        ///     the name of the argument. The required arguments are always there.
        ///   - isFragmented: `true` for a document with fragments.
        /// - Returns: The root field.
        /// - Throws: The error of a type whose fields do not build.
        private func text(
            of path: [Step], name: String?, arguments: [String: (name: String, value: String)], isFragmented: Bool
        ) throws -> RootText {
            var inner = ""
            for (index, step) in path.enumerated().reversed() {
                let isLast = index == path.count - 1
                let given = isLast ? arguments : [:]
                let definitions = step.field.args.sorted { $0.key < $1.key }
                let written = try definitions.compactMap { argument, definition -> String? in
                    if let override = given[argument] {
                        return "\(override.name): \(override.value)"
                    }
                    guard definition.type is GraphQLNonNull, definition.defaultValue == nil else {
                        return nil
                    }
                    return "\(argument): \(try GraphQLFieldMarksCoverageTests.literal(of: definition.type))"
                }
                let argumentText = written.isEmpty ? "" : "(\(written.joined(separator: ", ")))"
                let selection: String
                if isLast {
                    selection = getNamedType(type: step.field.type) is any GraphQLLeafType ? "" : " { __typename }"
                } else {
                    selection = " { \(inner) }"
                }
                let writtenName = isLast ? name ?? step.name : step.name
                if index == 0 {
                    return RootText(
                        root: step.name, rootType: step.type.name, written: writtenName,
                        rest: argumentText + selection, isFragmented: isFragmented)
                }
                let field = writtenName + argumentText + selection
                inner = isFragmented ? "... on \(step.type.name) { \(field) }" : field
            }
            throw GraphQLError(message: "A path has no field.")
        }

        /// Tells if the rewrite of the endpoint reads the aliased document as the canonical one. A name that the
        /// schema has, or that is the alias of two names, is no alias case.
        ///
        /// - Parameter aliasCase: The case.
        /// - Returns: `true` when both documents give the same fields with the same arguments.
        private func isAccepted(_ aliasCase: AliasCase) async -> Bool {
            func fields(_ text: RootText) async -> [GraphQLRootField]? {
                try? await GraphQLRootFields.select(
                    query: text.document(aliasCase.operation), variables: text.variables, operationName: nil,
                    schema: schema, rules: rules)
            }
            guard let canonical = await fields(aliasCase.canonical), let aliased = await fields(aliasCase.aliased) else {
                return false
            }
            let nestedCoordinates = { (field: GraphQLRootField) in field.nestedFields.map(\.coordinate) }
            let nestedArguments = { (field: GraphQLRootField) in field.nestedFields.map(\.arguments) }
            return canonical.map(\.coordinate) == aliased.map(\.coordinate)
                && canonical.map(\.arguments) == aliased.map(\.arguments)
                && canonical.map(nestedCoordinates) == aliased.map(nestedCoordinates)
                && canonical.map(nestedArguments) == aliased.map(nestedArguments)
        }
    }

    /// Gives the cases of a group, and its endpoint.
    ///
    /// - Parameter group: The group.
    /// - Returns: The endpoint and the cases.
    /// - Throws: The error of a schema that does not build.
    private static func cases(of group: Group) async throws -> (endpoint: any GraphQLEndpoint, cases: Cases) {
        let endpoint = GraphQLFieldMarksCoverageTests.endpoint(group).endpoint
        let maker = CaseMaker(schema: try buildSchema(source: endpoint.schema), rules: executionRules(of: group))
        return (endpoint, try await maker.cases())
    }

    // MARK: - What the cases cover

    /// The places of an alias of a noun whose fields take arguments and input objects.
    private static let argumentPlaces: Set<Place> = [.rootField, .argument, .inputField, .inputVariable]

    /// The places where the cases of each group reach a check, at the gate of the package. `environment` has no
    /// alias.
    private static let checkedPlaces: [Group: Set<Place>] = [
        .files: argumentPlaces, .mcpServers: argumentPlaces, .sessions: Set(Place.allCases),
        .snapshots: [.rootField], .git: [.argument],
    ]

    /// The places where the cases of each group reach a check, at the composed endpoint. In `snapshots`, only
    /// `rollbackTimeline` has an alias and a check. It is not a field of the group.
    private static let composedPlaces: [Group: Set<Place>] = [
        .files: argumentPlaces, .mcpServers: argumentPlaces, .sessions: Set(Place.allCases), .git: [.argument],
    ]

    /// The groups whose group fields have an alias in the composed schema.
    private static let groupsWithGroupAliases: Set<Group> = [.files, .mcpServers, .sessions]

    /// A declared alias that the rewrite does not read has no case for a rule, so a change of the rewrite that
    /// drops one must fail here.
    @Test("the rewrite of each group reads each declared alias", arguments: Group.allCases)
    func theRewriteReadsEachDeclaredAlias(_ group: Group) async throws {
        let cases = try await Self.cases(of: group).cases

        #expect(cases.rejected == [])
        #expect(cases.accepted.isEmpty == (group == .environment))
    }

    // MARK: - The deny rule

    /// A deny rule on one work of a gate: the same field, the same operation and the same arguments.
    private struct DenyWork: GraphQLFieldCheck {
        /// The works that the rule denies.
        let denied: [GraphQLFieldWork]

        /// Denies a work whose texts have the bytes of the texts of a denied work.
        ///
        /// - Parameter work: The work that the gate gives.
        /// - Returns: The denial, or `nil`.
        func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
            // The bytes of the texts, as each check of the package compares them.
            let isDenied = denied.contains { other in
                other.field.hasSameBytes(as: work.field) && other.operation.op.hasSameBytes(as: work.operation.op)
                    && other.fieldArgumentsJSON.hasSameBytes(as: work.fieldArgumentsJSON)
                    && other.rootArgumentsJSON.hasSameBytes(as: work.rootArgumentsJSON)
            }
            return isDenied ? GraphQLFieldDenial(code: deniedCode, message: "A rule denies this.") : nil
        }
    }

    // MARK: - The door of the endpoint of the package

    @Test("a deny rule refuses each alias name at the gate of the package endpoint", arguments: Group.allCases)
    func theGateOfThePackageRefusesEachAlias(_ group: Group) async throws {
        let (endpoint, cases) = try await Self.cases(of: group)
        var passed: [String] = []
        var checked: Set<Place> = []
        var checkedInFragments: Set<Place> = []
        for aliasCase in cases.accepted {
            let record = ComposedGraphQLPrePassTests.RecordingCheck()
            _ = await GraphQLGate.check(
                query: aliasCase.canonical.document(aliasCase.operation), variables: aliasCase.canonical.variables,
                operationName: nil, endpoint: endpoint, viewer: nil, checks: [record])
            // A field with no operation has no work, so no rule is about it.
            let works = record.works.filter { $0.field == aliasCase.ruleField }
            guard !works.isEmpty else {
                continue
            }
            if aliasCase.canonical.isFragmented {
                checkedInFragments.insert(aliasCase.place)
            } else {
                checked.insert(aliasCase.place)
            }
            let denial = await GraphQLGate.check(
                query: aliasCase.aliased.document(aliasCase.operation), variables: aliasCase.aliased.variables,
                operationName: nil, endpoint: endpoint, viewer: nil, checks: [DenyWork(denied: works)])
            if denial?.code != Self.deniedCode {
                passed.append("\(aliasCase): \(denial?.code ?? "ALLOWED")")
            }
        }

        #expect(passed == [], "\(passed.count) of \(cases.accepted.count) alias cases pass the rule")
        #expect(checked == Self.checkedPlaces[group, default: []])
        #expect(checkedInFragments == Self.checkedPlaces[group, default: []])
    }

    /// The facts of a query with only reads are `read` also for a name that the facts do not know. So the cases of
    /// `sessions`, which has a read that uses the network, must have an alias of a field name that gives the fact
    /// `network`: only such a case shows that the facts read the alias. The facts do not depend on the name of an
    /// argument.
    @Test("the facts of a query with an alias name are the facts of its field", arguments: Group.allCases)
    func theFactsOfAnAliasAreTheFactsOfItsField(_ group: Group) async throws {
        let (endpoint, cases) = try await Self.cases(of: group)
        var different: [String] = []
        var aliasOfANetworkRead = false
        for aliasCase in cases.accepted where aliasCase.operation == .query {
            let facts = { (text: RootText) in
                GraphQLQueryFacts.facts(
                    of: GraphQLArguments(query: text.document(.query), variables: text.variables), on: endpoint)
            }
            let (canonical, aliased) = (facts(aliasCase.canonical), facts(aliasCase.aliased))
            let isFieldName = aliasCase.place == .rootField || aliasCase.place == .nestedField
            aliasOfANetworkRead = aliasOfANetworkRead || isFieldName && Set(canonical) == [.read, .network]
            if canonical != aliased {
                different.append("\(aliasCase): \(aliased.map(\.rawValue)) for \(canonical.map(\.rawValue))")
            }
        }

        #expect(different == [])
        #expect(aliasOfANetworkRead == (group == .sessions))
    }

    // MARK: - The door of the composed endpoint

    /// The code of a document that the composed schema does not take.
    private static let invalidCode = "GRAPHQL_VALIDATION_FAILED"

    /// Gives the catalog group of an endpoint of the package.
    ///
    /// - Parameter endpoint: The endpoint.
    /// - Returns: The group.
    /// - Throws: An error for an endpoint of another package.
    private static func catalogGroup(of endpoint: any GraphQLEndpoint) throws -> GraphQLCatalogGroup {
        switch endpoint {
        case let files as FilesGraph: files.catalogGroup
        case let snapshots as SnapshotsGraph: snapshots.catalogGroup
        case let sessions as SessionsGraph: sessions.catalogGroup
        case let servers as MCPServersGraph: servers.catalogGroup
        case let git as GitGraph: git.catalogGroup
        case let environment as EnvironmentGraph: environment.catalogGroup
        default: throw GraphQLError(message: "The endpoint has no catalog group.")
        }
    }

    /// Runs one document on the composed endpoint with one check.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of the variables.
    ///   - composed: The endpoint.
    ///   - check: The check of the gate.
    /// - Returns: The response.
    /// - Throws: An error of the run or of the decode.
    private static func run(
        _ document: String, variables: [String: Map], on composed: ComposedGraphQLEndpoint,
        checkedBy check: any GraphQLFieldCheck
    ) async throws -> ComposedGraphQLPrePassTests.Response {
        let json = try await composed.with(session: session, gate: ComposedGraphQLGate(checks: [check]))
            .execute(query: document, variables: variables, operationName: nil, viewer: nil)
        return try JSONDecoder().decode(ComposedGraphQLPrePassTests.Response.self, from: Data(json.utf8))
    }

    /// Each alias of the package, written under its group in a document of the composed schema, is refused: by the
    /// rule, or because the composed schema does not take the name, so that no group runs. The composed endpoint
    /// gives its gate documents with canonical names only, so this door does not depend on the rules that the
    /// package declares. This test keeps it so.
    @Test("a deny rule refuses each alias name at the composed endpoint", arguments: Group.allCases)
    func theComposedEndpointRefusesEachAlias(_ group: Group) async throws {
        let (endpoint, cases) = try await Self.cases(of: group)
        let catalogGroup = try Self.catalogGroup(of: endpoint)
        let composed = try ComposedGraphQLEndpoint(groups: [catalogGroup])
        var passed: [String] = []
        var checked: Set<Place> = []
        var checkedInFragments: Set<Place> = []
        for aliasCase in cases.accepted where aliasCase.operation != .subscription {
            let fields = catalogGroup.packageFields(of: aliasCase.operation)
            // The composed name of the root field. A root field that the group does not give has no composed call.
            guard let name = fields.first(where: { $0.value == aliasCase.canonical.root })?.key,
                let groupType = catalogGroup.typeName(of: aliasCase.operation)
            else {
                continue
            }
            let document = { (text: RootText) in
                let written = text.written == text.root ? name : text.written
                return text.document(aliasCase.operation, selecting: written + text.rest, on: groupType) { selection in
                    "\(catalogGroup.name) { \(selection) }"
                }
            }
            let record = ComposedGraphQLPrePassTests.RecordingCheck()
            _ = try await Self.run(
                document(aliasCase.canonical), variables: aliasCase.canonical.variables, on: composed,
                checkedBy: record)
            let works = record.works.filter { $0.field == aliasCase.ruleField }
            guard !works.isEmpty else {
                continue
            }
            if aliasCase.canonical.isFragmented {
                checkedInFragments.insert(aliasCase.place)
            } else {
                checked.insert(aliasCase.place)
            }
            let response = try await Self.run(
                document(aliasCase.aliased), variables: aliasCase.aliased.variables, on: composed,
                checkedBy: DenyWork(denied: works))
            let ran = response.data.map { $0 != .null } ?? false
            if ran || ![Self.deniedCode, Self.invalidCode].contains(response.firstCode) {
                passed.append("\(aliasCase): \(response.firstCode ?? "no error"), data: \(ran)")
            }
        }

        #expect(passed == [])
        #expect(checked == Self.composedPlaces[group, default: []])
        #expect(checkedInFragments == Self.composedPlaces[group, default: []])
    }

    @Test("a deny rule refuses each alias of a group field at the composed endpoint", arguments: Group.allCases)
    func theComposedEndpointRefusesEachGroupAlias(_ group: Group) async throws {
        let endpoint = GraphQLFieldMarksCoverageTests.endpoint(group).endpoint
        let composed = try ComposedGraphQLEndpoint(groups: [try Self.catalogGroup(of: endpoint)])
        let maker = CaseMaker(schema: composed.composed.schema, rules: composed.nameRules)
        let made = try await maker.cases()
        let cases = made.accepted.filter { $0.operation != .subscription }
        var passed: [String] = []
        var checked = 0
        var checkedInFragments = 0
        for aliasCase in cases {
            let record = ComposedGraphQLPrePassTests.RecordingCheck()
            _ = try await Self.run(
                aliasCase.canonical.document(aliasCase.operation), variables: aliasCase.canonical.variables,
                on: composed, checkedBy: record)
            guard !record.works.isEmpty else {
                continue
            }
            if aliasCase.canonical.isFragmented {
                checkedInFragments += 1
            } else {
                checked += 1
            }
            let response = try await Self.run(
                aliasCase.aliased.document(aliasCase.operation), variables: aliasCase.aliased.variables,
                on: composed, checkedBy: DenyWork(denied: record.works))
            if response.firstCode != Self.deniedCode {
                passed.append("\(aliasCase): \(response.firstCode ?? "ran")")
            }
        }

        #expect(passed == [], "\(passed.count) of \(cases.count) alias cases pass the rule")
        #expect(made.rejected == [])
        #expect((checked > 0) == Self.groupsWithGroupAliases.contains(group))
        #expect((checkedInFragments > 0) == Self.groupsWithGroupAliases.contains(group))
    }
}
