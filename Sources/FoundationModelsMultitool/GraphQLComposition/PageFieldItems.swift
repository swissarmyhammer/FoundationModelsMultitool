// The page field that a composed document left out above `items` (forgiving
// tools).
//
// A model selects `items` on an object that is not itself a page but has one:
// `git { changes { items { path status } } }` gave 'GitChanges has no field
// "items"' (bench default24b, django__django-14855), though `changes` has the
// page `files`. When a type has no `items` field and exactly one page field
// that needs no argument, the composer puts the `items` selection inside that
// field, and the response has a warning that names it.

import FoundationModelsExtras
import GraphQL

/// Puts `items { ... }` selected on a type that is no page inside the one page field of the type.
enum PageFieldItems {
    /// The code of the warning of a document whose `items` selections went into a page field.
    static let warningCode = "PAGE_FIELD_ADDED"

    /// The document with the page fields, and the path of each.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// The path of each page field that the run added, for example `git.changes.files`.
        let paths: [String]

        /// The warning of the response that names each page field.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "items was selected on a type that is no page, so the run selected it in the one page "
                    + "field of the type: \(paths.map { "\($0) { items { ... } }" }.joined(separator: ", ")). "
                    + "Select items in the page field.",
                code: warningCode)
        }
    }

    /// Gives the document with each `items` selection on a type that is no page inside the page field of the type.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document, or `nil` when no selection needs a page field or the text does not parse.
    static func wrapped(_ query: String, schema: GraphQLSchema) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        let bytes = Array(query.utf8)
        var wraps: [(start: Int, end: Int, field: String, path: String)] = []
        for case let operation as OperationDefinition in document.definitions {
            let root: GraphQLNamedType? =
                switch operation.operation {
                case .query: schema.queryType
                case .mutation: schema.mutationType
                case .subscription: nil
                }
            if let root {
                collect(in: operation.selectionSet, of: root, path: [], bytes: bytes, into: &wraps)
            }
        }
        guard !wraps.isEmpty else {
            return nil
        }
        var edited = bytes
        let insertions = wraps.flatMap { wrap in
            [(offset: wrap.start, text: "\(wrap.field) { "), (offset: wrap.end, text: " }")]
        }
        for insertion in insertions.sorted(by: { lhs, rhs in lhs.offset > rhs.offset }) {
            edited.insert(contentsOf: Array(insertion.text.utf8), at: insertion.offset)
        }
        return Outcome(
            query: String(decoding: edited, as: UTF8.self),
            paths: wraps.sorted { lhs, rhs in lhs.start < rhs.start }.map(\.path))
    }

    /// Collects the wraps of one selection set of a type, and of each selection set under it.
    private static func collect(
        in selectionSet: SelectionSet, of type: GraphQLNamedType, path: [String], bytes: [UInt8],
        into wraps: inout [(start: Int, end: Int, field: String, path: String)]
    ) {
        guard let fields = MissingSelections.fields(of: type) else {
            return
        }
        for case let field as Field in selectionSet.selections {
            guard let child = field.selectionSet else {
                continue
            }
            if field.name.value == PageItems.itemsField, fields[PageItems.itemsField] == nil {
                if let pageField = onlyPageField(of: fields), let start = field.loc?.start, let open = child.loc?.start {
                    let end = MissingSelections.afterBalanced(
                        in: bytes, from: open, open: UInt8(ascii: "{"), close: UInt8(ascii: "}"))
                    wraps.append((start, end, pageField, (path + [pageField]).joined(separator: ".")))
                }
                continue
            }
            if let fieldType = getNamedType(type: fields[field.name.value]?.type) {
                collect(in: child, of: fieldType, path: path + [field.name.value], bytes: bytes, into: &wraps)
            }
        }
    }

    /// Gives the name of the one field of a type whose type is a page and that needs no argument.
    ///
    /// - Parameter fields: The fields of the type.
    /// - Returns: The name, or `nil` when the type has no such field or more than one.
    private static func onlyPageField(of fields: GraphQLFieldMap) -> String? {
        let pages = fields.filter { _, field in
            guard let type = getNamedType(type: field.type), let pageFields = MissingSelections.fields(of: type),
                let items = pageFields[PageItems.itemsField], items.type is GraphQLList
                    || (items.type as? GraphQLNonNull)?.ofType is GraphQLList
            else {
                return false
            }
            return !field.args.values.contains { argument in
                argument.type is GraphQLNonNull && argument.defaultValue == nil
            }
        }
        return pages.count == 1 ? pages.keys.first : nil
    }
}
