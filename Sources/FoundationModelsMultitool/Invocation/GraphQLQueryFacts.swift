// `GraphQLQueryFacts` — what a GraphQL query inside a snippet does, for the
// facts of its call (card ^cw9cwjp).
//
// A query reads, but its fields can do more: a query of a share of `sessions`
// reads iCloud, and a field of an endpoint of a host can ask a server or send
// something. The field marks of an endpoint say what its fields do. The facts
// come from those marks and from the names of the fields of the document:
//
// - A door of this line repairs a wrong spelling of a name before it runs the
//   document (the name rewrite of Extras), so the names are read after the same
//   repair. A document that the repair cannot read has each fact.
// - A call has `read`, and each fact of each operation of a mark whose field
//   the document names. The names are compared with no types, so an alias or a
//   fragment does not hide a field. A field of the same name on another type
//   counts too: the call can have a fact that it does not need, and never the
//   other way.
// - A root query field of an endpoint of a host that no mark gives an
//   operation is not known, so it can use the network. The standard field
//   `cursor` gives only the place in the change feed, and does not count. The
//   endpoints of this package state each network read with its mark.
// - An operation of an endpoint of a host that does not only read and has
//   `change` alone can be a guess of Extras for an operation that declares no
//   facts, so the call has each fact.
//
// A nested field with no mark is a part of the data of its root field: an
// endpoint marks a nested field that does work of its own (Extras
// SHARED-SURFACES, "NESTED MARKS").

import FoundationModelsExtras
import GraphQL

/// The facts of a GraphQL document that holds only queries.
enum GraphQLQueryFacts {
    /// The facts of a query on one endpoint: the endpoint of a `GraphQLTool`.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the call, whose document holds only
    ///     queries.
    ///   - endpoint: The endpoint.
    /// - Returns: The facts, in the order of `OperationFact`. Each fact when
    ///   the names of the document cannot be read.
    static func facts(of arguments: GraphQLArguments, on endpoint: any GraphQLEndpoint) -> [OperationFact] {
        if let composed = endpoint as? ComposedGraphQLEndpoint {
            return facts(of: arguments, on: composed)
        }
        guard let schema = try? buildSchema(source: endpoint.schema),
            let names = SelectedFields(of: arguments, repairedFor: schema, by: endpoint.nameRules)
        else {
            return InnerCallFacts.unknown
        }
        return ordered(
            facts(
                marks: endpoint.fieldMarks, rootFields: names.roots, selected: names.all,
                isOfThisPackage: isOfThisPackage(endpoint)))
    }

    /// The facts of a query on the one schema of some groups: the document of
    /// `tools.graphql`.
    ///
    /// The root fields of such a document are the groups, and the root field
    /// `search`, which runs the `search` of each group. The marks of a group
    /// are the marks of its endpoint, which the gate of the call reads. The
    /// endpoint comes from the resolver of the group with no session, as for
    /// the version of the composed schema.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the call, whose document holds only
    ///     queries.
    ///   - composed: The composed endpoint of the groups.
    /// - Returns: The facts, in the order of `OperationFact`. Each fact for a
    ///   closed endpoint, and when the names of the document cannot be read.
    static func facts(of arguments: GraphQLArguments, on composed: ComposedGraphQLEndpoint) -> [OperationFact] {
        guard let groups = try? composed.composed.owner.openGroups(),
            let names = SelectedFields(
                of: arguments, repairedFor: composed.composed.schema,
                by: ComposedGraphQLSchema.nameRules(of: groups))
        else {
            return InnerCallFacts.unknown
        }
        let searches = names.roots.contains(GraphQLCatalogGroup.Standard.search)
        let selected = names.all.union(searches ? [GraphQLCatalogGroup.Standard.search] : [])
        let queried = groups.filter { group in searches || names.roots.contains(group.name) }
        return ordered(
            queried.reduce(into: [.read]) { all, group in
                let fields = group.standardFields.query.merging(group.extraFields.query) { standard, _ in standard }
                let rootFields = Set(selected.compactMap { fields[$0] })
                all.formUnion(
                    facts(
                        marks: group.endpoint(nil).fieldMarks, rootFields: rootFields,
                        selected: selected.union(rootFields),
                        isOfThisPackage: group.owner == GraphQLCatalogGroup.multitoolOwner))
            })
    }

    /// Tells whether an endpoint is an endpoint of this package.
    ///
    /// - Parameter endpoint: The endpoint.
    /// - Returns: `true` for each GraphQL endpoint type of this package.
    private static func isOfThisPackage(_ endpoint: any GraphQLEndpoint) -> Bool {
        switch endpoint {
        case is EnvironmentGraph, is FilesGraph, is GitGraph, is MCPServersGraph, is SessionsGraph, is SnapshotsGraph:
            true
        default:
            false
        }
    }

    /// The facts of a query on the one schema of some groups: the document of
    /// `tools.graphql`.
    ///
    /// The root fields of such a document are the groups, and the root field
    /// `search`, which runs the `search` of each group. The marks of a group
    /// are the marks of its endpoint, which the gate of the call reads. The
    /// endpoint comes from the resolver of the group with no session, as for
    /// the version of the composed schema.
    ///
    /// - Parameters:
    ///   - document: The document, which holds only queries.
    ///   - groups: The groups of the schema.
    /// - Returns: The facts, in the order of `OperationFact`.
    static func facts(of document: Document, on groups: [GraphQLCatalogGroup]) -> [OperationFact] {
        let names = SelectedFields(of: document)
        let searches = names.roots.contains(GraphQLCatalogGroup.Standard.search)
        let selected = names.all.union(searches ? [GraphQLCatalogGroup.Standard.search] : [])
        let queried = groups.filter { group in searches || names.roots.contains(group.name) }
        return ordered(
            queried.reduce(into: [.read]) { all, group in
                let fields = group.standardFields.query.merging(group.extraFields.query) { standard, _ in standard }
                let rootFields = Set(selected.compactMap { fields[$0] })
                all.formUnion(
                    facts(
                        marks: group.endpoint(nil).fieldMarks, rootFields: rootFields,
                        selected: selected.union(rootFields),
                        isOfThisPackage: group.owner == GraphQLCatalogGroup.multitoolOwner))
            })
    }

    /// Gives facts in the order of `OperationFact`.
    ///
    /// - Parameter facts: The facts.
    /// - Returns: The facts, in order.
    private static func ordered(_ facts: Set<OperationFact>) -> [OperationFact] {
        OperationFact.allCases.filter(facts.contains)
    }

    /// The facts of a query of one endpoint.
    ///
    /// - Parameters:
    ///   - marks: The field marks of the endpoint.
    ///   - rootFields: The root query fields of the endpoint that the query can
    ///     select.
    ///   - selected: The name of each field that the query selects, at each
    ///     depth.
    ///   - isOfThisPackage: `true` for an endpoint of this package.
    /// - Returns: `read`, the facts of the operations of the selected fields,
    ///   and the facts of what is not known on an endpoint of a host.
    private static func facts(
        marks: GraphQLFieldMarks, rootFields: Set<String>, selected: Set<String>, isOfThisPackage: Bool
    ) -> Set<OperationFact> {
        let changeRoots = [OperationType.mutation, .subscription].map(\.conventionalRootTypeName)
        let operations = marks.coordinates.flatMap { coordinate -> [GraphQLFieldOperation] in
            let parts = coordinate.split(separator: ".").map(String.init)
            guard let type = parts.first, let field = parts.last, !changeRoots.contains(type),
                selected.contains(field)
            else {
                return []
            }
            return marks[coordinate]?.operations ?? []
        }
        let declared = Set(operations.flatMap(\.facts)).union([.read])
        guard !isOfThisPackage else {
            return declared
        }
        if operations.contains(where: { !$0.isReadOnly && $0.facts == [.change] }) {
            return Set(InnerCallFacts.unknown)
        }
        let isNotKnown = { (field: String) in
            field != GraphQLCatalogGroup.Standard.cursor && !field.hasPrefix(introspectionPrefix)
                && (marks["\(OperationType.query.conventionalRootTypeName).\(field)"]?.operations.isEmpty ?? true)
        }
        return rootFields.contains(where: isNotKnown) ? declared.union([.network]) : declared
    }

    /// The start of the name of each field of introspection, which reads only
    /// the schema.
    private static let introspectionPrefix = "__"
}

/// The names of the fields that a document selects.
private struct SelectedFields {
    /// The name of each field that an operation selects at its root, also
    /// through a fragment.
    private(set) var roots: Set<String> = []

    /// The name of each field of the document, at each depth.
    private(set) var all: Set<String> = []

    /// Reads the names of the document of a call, after the name repair of its
    /// door.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the call.
    ///   - schema: The schema of the door.
    ///   - rules: The name rules of the door.
    /// - Returns: `nil` when the repair cannot read the document, or finds two
    ///   names for one.
    init?(of arguments: GraphQLArguments, repairedFor schema: GraphQLSchema, by rules: GraphQLNameRules) {
        guard
            let rewritten = try? DocumentRewriter(for: schema, rules: rules).rewrittenDocument(
                from: arguments.query, variables: arguments.variables, operationName: arguments.operationName),
            rewritten.ties.isEmpty, let document = try? parse(source: rewritten.text)
        else {
            return nil
        }
        self.init(of: document)
    }

    /// Reads the names of a document.
    ///
    /// - Parameter document: The document.
    private init(of document: Document) {
        let fragments = Dictionary(
            document.definitions.compactMap { $0 as? FragmentDefinition }.map { ($0.name.value, $0.selectionSet) }
        ) { first, _ in first }
        var spread: Set<String> = []
        for operation in document.definitions.compactMap({ $0 as? OperationDefinition }) {
            readRoots(of: operation.selectionSet, fragments: fragments, spread: &spread)
        }
        for selectionSet in document.definitions.compactMap({ ($0 as? OperationDefinition)?.selectionSet })
            + fragments.values
        {
            readAll(of: selectionSet)
        }
    }

    /// Adds the root fields of a selection set of an operation.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - fragments: The selection set of each fragment, by its name.
    ///   - spread: The fragments read already, so that a cycle ends.
    private mutating func readRoots(
        of selectionSet: SelectionSet, fragments: [String: SelectionSet], spread: inout Set<String>
    ) {
        for selection in selectionSet.selections {
            if let field = selection as? Field {
                roots.insert(field.name.value)
            } else if let inline = selection as? InlineFragment {
                readRoots(of: inline.selectionSet, fragments: fragments, spread: &spread)
            } else if let named = selection as? FragmentSpread, spread.insert(named.name.value).inserted,
                let fragment = fragments[named.name.value]
            {
                readRoots(of: fragment, fragments: fragments, spread: &spread)
            }
        }
    }

    /// Adds each field of a selection set and of each set below it. A spread
    /// needs no step: the set of its fragment is read on its own.
    ///
    /// - Parameter selectionSet: The selection set.
    private mutating func readAll(of selectionSet: SelectionSet) {
        for selection in selectionSet.selections {
            if let field = selection as? Field {
                all.insert(field.name.value)
                field.selectionSet.map { readAll(of: $0) }
            } else if let inline = selection as? InlineFragment {
                readAll(of: inline.selectionSet)
            }
        }
    }
}
