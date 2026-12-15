// The `items` of a page that a composed document left out (forgiving tools).
//
// A list field of a group gives a page: `items`, `nextCursor` and `total`.
// A model sometimes selects the fields of an item on the page itself, for
// example `status { files { path status } }`, and the engine refuses the
// document ('GitStatusFilePage has no field "path"') (bench default24b,
// django__django-14580 and others).
//
// When each field of the selection of a page is a field of the item type and
// not of the page type, the composer wraps the selection in `items { ... }`,
// and the response has a warning that names each page.

import FoundationModelsExtras
import GraphQL

/// Wraps in `items { ... }` the selection of a page that selects only the fields of its items.
enum PageItems {
    /// The code of the warning of a document whose page selections went into `items`.
    static let warningCode = "PAGE_ITEMS_ADDED"

    /// The name of the list field of a page.
    static let itemsField = "items"

    /// One selection that went into `items`.
    struct Wrap: Equatable {
        /// The path of the page field, by the names of the document, for example `git.status.files`.
        let path: String

        /// The fields of the selection, for example `["path", "status"]`.
        let fields: [String]
    }

    /// The document with the selections in `items`, and the selections.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// The selections, in the order of the document.
        let wraps: [Wrap]

        /// The warning of the response that names each page.
        var warning: ResponseWarning {
            let named = wraps.map { wrap in
                "\(wrap.path) { \(itemsField) { \(wrap.fields.joined(separator: " ")) } }"
            }.joined(separator: ", ")
            return ResponseWarning(
                message: "A page was selected with the fields of its items, so the run selected them in items: "
                    + "\(named). A page has items and nextCursor: select the fields of an item in items { ... }.",
                code: warningCode)
        }
    }

    /// Gives the document with each page selection of item fields in `items`.
    ///
    /// The document must be one that ``GraphQLDocumentDoor`` admitted: this parse reads the text again, with
    /// locations.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document with the wraps, or `nil` when no page selection needs one or the text does not parse.
    static func wrapped(_ query: String, schema: GraphQLSchema) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        let bytes = Array(query.utf8)
        var wraps: [(open: Int, close: Int, wrap: Wrap)] = []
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
            [(offset: wrap.open + 1, text: " \(itemsField) {"), (offset: wrap.close, text: "} ")]
        }
        for insertion in insertions.sorted(by: { lhs, rhs in lhs.offset > rhs.offset }) {
            edited.insert(contentsOf: Array(insertion.text.utf8), at: insertion.offset)
        }
        return Outcome(
            query: String(decoding: edited, as: UTF8.self),
            wraps: wraps.sorted { lhs, rhs in lhs.open < rhs.open }.map(\.wrap))
    }

    /// Collects the wraps of one selection set of a type, and of each selection set under it.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - type: The type of the selection set.
    ///   - path: The names of the fields down to the selection set.
    ///   - bytes: The UTF-8 bytes of the document.
    ///   - wraps: The wraps so far, each with the offsets of the `{` and of the `}` of its selection set.
    private static func collect(
        in selectionSet: SelectionSet, of type: GraphQLNamedType, path: [String], bytes: [UInt8],
        into wraps: inout [(open: Int, close: Int, wrap: Wrap)]
    ) {
        for case let field as Field in selectionSet.selections {
            guard let child = field.selectionSet,
                let fieldType = getNamedType(type: MissingSelections.fields(of: type)?[field.name.value]?.type)
            else {
                continue
            }
            let fieldPath = path + [field.name.value]
            if let itemType = itemType(of: fieldType, selecting: child), let open = child.loc?.start {
                let close =
                    MissingSelections.afterBalanced(
                        in: bytes, from: open, open: UInt8(ascii: "{"), close: UInt8(ascii: "}")) - 1
                let names = child.selections.compactMap { selection in (selection as? Field)?.name.value }
                wraps.append(
                    (open, close, Wrap(path: fieldPath.joined(separator: "."), fields: names)))
                collect(in: child, of: itemType, path: fieldPath + [itemsField], bytes: bytes, into: &wraps)
            } else {
                collect(in: child, of: fieldType, path: fieldPath, bytes: bytes, into: &wraps)
            }
        }
    }

    /// Gives the item type of a page whose selection selects only fields of its items.
    ///
    /// - Parameters:
    ///   - type: The type of the field.
    ///   - selectionSet: The selection of the field.
    /// - Returns: The item type, or `nil` when the type is no page, the selection has a fragment, or a field of the
    ///   selection is a field of the page or no field of the item.
    private static func itemType(of type: GraphQLNamedType, selecting selectionSet: SelectionSet) -> GraphQLNamedType? {
        guard let pageFields = MissingSelections.fields(of: type),
            let itemType = getNamedType(type: pageFields[itemsField]?.type),
            MissingSelections.isComposite(itemType),
            let itemFields = MissingSelections.fields(of: itemType)
        else {
            return nil
        }
        var selected = 0
        for selection in selectionSet.selections {
            guard let field = selection as? Field else {
                return nil
            }
            let name = field.name.value
            if name == "__typename" {
                continue
            }
            guard pageFields[name] == nil, itemFields[name] != nil else {
                return nil
            }
            selected += 1
        }
        return selected > 0 ? itemType : nil
    }
}
