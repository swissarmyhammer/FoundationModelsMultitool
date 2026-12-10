// `GraphQLQueryNetwork` — tells whether a GraphQL query inside a snippet can
// use the network, for the fact `network` of its call (card ^cw9cwjp).
//
// A query only reads, but an endpoint can read over the network: a query of a
// share of `sessions` reads iCloud, and an endpoint of a host can ask a server.
// The field marks of an endpoint say what its fields do. The answer comes from
// those marks and from the names of the fields of the document:
//
// - A field that the document names, whose mark has an operation with the fact
//   `network`, uses the network. The names are compared with no types, so an
//   alias or a fragment does not hide a field. A field of the same name on
//   another type counts too: the answer can say `network` for a query that
//   does not use it, and never the other way.
// - A root query field of an endpoint of a host that no mark gives an
//   operation is not known, so it can use the network. The standard field
//   `cursor` gives only the place in the change feed, and does not count. The
//   endpoints of this package state each network read with its mark.

import FoundationModelsExtras
import GraphQL

/// Tells whether a GraphQL query can use the network.
enum GraphQLQueryNetwork {
    /// Tells whether a query on one endpoint can use the network: the endpoint
    /// of a `GraphQLTool`.
    ///
    /// - Parameters:
    ///   - document: The document, which holds only queries.
    ///   - endpoint: The endpoint.
    /// - Returns: `true` when the query can use the network.
    static func isUsed(by document: Document, on endpoint: any GraphQLEndpoint) -> Bool {
        if let composed = endpoint as? ComposedGraphQLEndpoint {
            guard let groups = try? composed.composed.owner.openGroups() else {
                return true
            }
            return isUsed(by: document, on: groups)
        }
        let names = SelectedFields(of: document)
        return isUsed(
            marks: endpoint.fieldMarks, rootFields: names.roots, selected: names.all,
            isOfThisPackage: endpoint is any SchemaOnlyGroupSource)
    }

    /// Tells whether a query on the one schema of some groups can use the
    /// network: the document of `tools.graphql`.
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
    /// - Returns: `true` when the query can use the network.
    static func isUsed(by document: Document, on groups: [GraphQLCatalogGroup]) -> Bool {
        let names = SelectedFields(of: document)
        let searches = names.roots.contains(GraphQLCatalogGroup.Standard.search)
        let selected = names.all.union(searches ? [GraphQLCatalogGroup.Standard.search] : [])
        return groups.contains { group in
            guard searches || names.roots.contains(group.name) else {
                return false
            }
            let fields = group.standardFields.query.merging(group.extraFields.query) { standard, _ in standard }
            let rootFields = Set(selected.compactMap { fields[$0] })
            return isUsed(
                marks: group.endpoint(nil).fieldMarks, rootFields: rootFields, selected: selected.union(rootFields),
                isOfThisPackage: group.owner == GraphQLCatalogGroup.multitoolOwner)
        }
    }

    /// Tells whether a query of one endpoint can use the network.
    ///
    /// - Parameters:
    ///   - marks: The field marks of the endpoint.
    ///   - rootFields: The root query fields of the endpoint that the query can
    ///     select.
    ///   - selected: The name of each field that the query selects, at each
    ///     depth.
    ///   - isOfThisPackage: `true` for an endpoint of this package.
    /// - Returns: `true` when a selected field has the fact `network`, or when
    ///   a root field of an endpoint of a host has no operation.
    private static func isUsed(
        marks: GraphQLFieldMarks, rootFields: Set<String>, selected: Set<String>, isOfThisPackage: Bool
    ) -> Bool {
        let isNotKnown = { (field: String) in
            field != GraphQLCatalogGroup.Standard.cursor && !field.hasPrefix(introspectionPrefix)
                && (marks["\(OperationType.query.conventionalRootTypeName).\(field)"]?.operations.isEmpty ?? true)
        }
        if !isOfThisPackage, rootFields.contains(where: isNotKnown) {
            return true
        }
        let changeRoots = [OperationType.mutation, .subscription].map(\.conventionalRootTypeName)
        return marks.coordinates.contains { coordinate in
            let parts = coordinate.split(separator: ".").map(String.init)
            guard let type = parts.first, let field = parts.last, !changeRoots.contains(type),
                selected.contains(field)
            else {
                return false
            }
            return marks[coordinate]?.operations.contains { $0.facts.contains(.network) } ?? false
        }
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

    /// Reads the names of a document.
    ///
    /// - Parameter document: The document.
    init(of document: Document) {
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
