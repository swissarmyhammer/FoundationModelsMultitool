// The selections of object fields that a composed document left out
// (forgiving tools).
//
// A field of an object, interface or union type needs a selection of
// subfields. A model often selects such a field as a leaf, for example
// `show(id: "x") { title column }` where `column` is a `Column`. The engine
// then refuses the whole document ('must have a selection of subfields'),
// with no list of the subfields (bench default24b, django-13447).
//
// The composer gives such a field the fields of its type that give a value:
// each field of a scalar or enum type with no required argument, or
// `__typename` when the type has none (a union, or an object of objects
// only). The response has a warning that names each field and the fields it
// got.

import FoundationModelsExtras
import GraphQL

/// Adds a selection to each field of an object, interface or union type that a document selects with no subfields.
enum MissingSelections {
    /// The code of the warning of a document whose fields got a selection.
    static let warningCode = "SELECTION_ADDED"

    /// One selection that the composer added.
    struct Addition: Equatable {
        /// The path of the field, by the names of the document, for example `kanban.show.column`.
        let path: String

        /// The fields of the selection, for example `["id", "name"]`.
        let fields: [String]
    }

    /// The document with the selections, and the selections.
    struct Outcome {
        /// The text of the document with each selection after its field.
        let query: String

        /// The selections, in the order of the document.
        let additions: [Addition]

        /// The warning of the response that names each selection.
        var warning: ResponseWarning {
            let named = additions.map { addition in
                "\(addition.path) { \(addition.fields.joined(separator: " ")) }"
            }.joined(separator: ", ")
            let example = additions.first.map { addition in
                "\(addition.path.split(separator: ".").last ?? "") { \(addition.fields.first ?? "__typename") }"
            } ?? ""
            return ResponseWarning(
                message: "A field of an object type had no selection of subfields, so the run selected the fields "
                    + "of its type that give a value: \(named). Select the subfields that you need, for example "
                    + "\(example).",
                code: warningCode)
        }
    }

    /// Gives the selections of the object fields of a document that have none.
    ///
    /// The document must be one that ``GraphQLDocumentDoor`` admitted: the door gives a document with no locations,
    /// so this parse reads the text again, with the locations where the selections go.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document with the selections, or `nil` when each object field has a selection or the text does
    ///   not parse.
    static func added(_ query: String, schema: GraphQLSchema) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        var insertions: [(offset: Int, addition: Addition)] = []
        for definition in document.definitions {
            if let operation = definition as? OperationDefinition {
                let root: GraphQLNamedType? =
                    switch operation.operation {
                    case .query: schema.queryType
                    case .mutation: schema.mutationType
                    case .subscription: nil
                    }
                if let root {
                    collect(in: operation.selectionSet, of: root, path: [], schema: schema, into: &insertions)
                }
            } else if let fragment = definition as? FragmentDefinition,
                let type = schema.getType(name: fragment.typeCondition.name.value)
            {
                collect(
                    in: fragment.selectionSet, of: type, path: [fragment.name.value], schema: schema,
                    into: &insertions)
            }
        }
        guard !insertions.isEmpty else {
            return nil
        }
        var bytes = Array(query.utf8)
        // The location of a field of GraphQLSwift ends at its name (the parser takes it before the arguments), so the
        // end of the field comes from the text: its arguments and its directives.
        insertions = insertions.map { insertion in (fieldEnd(in: bytes, afterName: insertion.offset), insertion.addition) }
        for insertion in insertions.sorted(by: { lhs, rhs in lhs.offset > rhs.offset }) {
            let text = " { \(insertion.addition.fields.joined(separator: " ")) }"
            bytes.insert(contentsOf: Array(text.utf8), at: insertion.offset)
        }
        return Outcome(
            query: String(decoding: bytes, as: UTF8.self),
            additions: insertions.sorted { lhs, rhs in lhs.offset < rhs.offset }.map(\.addition))
    }

    /// Collects the selections of one selection set of a type, and of each selection set under it.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - type: The type of the selection set.
    ///   - path: The names of the fields down to the selection set.
    ///   - schema: The schema.
    ///   - insertions: The selections so far, each with the UTF-8 offset where it goes in the text.
    private static func collect(
        in selectionSet: SelectionSet, of type: GraphQLNamedType, path: [String], schema: GraphQLSchema,
        into insertions: inout [(offset: Int, addition: Addition)]
    ) {
        for selection in selectionSet.selections {
            if let inline = selection as? InlineFragment {
                let condition = inline.typeCondition.flatMap { named in schema.getType(name: named.name.value) }
                collect(in: inline.selectionSet, of: condition ?? type, path: path, schema: schema, into: &insertions)
                continue
            }
            guard let field = selection as? Field,
                let fieldType = getNamedType(type: fields(of: type)?[field.name.value]?.type)
            else {
                continue
            }
            let fieldPath = path + [field.name.value]
            if let child = field.selectionSet {
                collect(in: child, of: fieldType, path: fieldPath, schema: schema, into: &insertions)
            } else if isComposite(fieldType), let nameEnd = field.name.loc?.end {
                insertions.append(
                    (nameEnd, Addition(path: fieldPath.joined(separator: "."), fields: leafFields(of: fieldType))))
            }
        }
    }

    /// Gives the fields of an object or interface type.
    ///
    /// - Parameter type: The type.
    /// - Returns: The fields, or `nil` for a type with no fields to select.
    static func fields(of type: GraphQLNamedType) -> GraphQLFieldMap? {
        switch type {
        case let object as GraphQLObjectType: try? object.fields()
        case let interface as GraphQLInterfaceType: try? interface.fields()
        default: nil
        }
    }

    /// Tells if a type needs a selection of subfields: an object, an interface or a union.
    ///
    /// - Parameter type: The type.
    /// - Returns: `true` for a composite type.
    static func isComposite(_ type: GraphQLNamedType) -> Bool {
        type is GraphQLObjectType || type is GraphQLInterfaceType || type is GraphQLUnionType
    }

    /// Gives the fields of a type that give a value: each field of a scalar or enum type that is not deprecated and
    /// has no required argument, in the order of the type, or `__typename` when the type has none.
    ///
    /// - Parameter type: The composite type.
    /// - Returns: The names of the fields.
    private static func leafFields(of type: GraphQLNamedType) -> [String] {
        let leaves = (fields(of: type) ?? [:]).compactMap { name, field -> String? in
            let named = getNamedType(type: field.type)
            guard named is GraphQLScalarType || named is GraphQLEnumType, field.deprecationReason == nil,
                !field.args.values.contains(where: { argument in
                    argument.type is GraphQLNonNull && argument.defaultValue == nil
                })
            else {
                return nil
            }
            return name
        }
        return leaves.isEmpty ? ["__typename"] : leaves
    }

    /// Gives the UTF-8 offset of the end of a field that has no selection set: after its arguments and its
    /// directives, each with its arguments.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes of the document.
    ///   - nameEnd: The offset of the end of the name of the field.
    /// - Returns: The offset after the last part of the field.
    private static func fieldEnd(in bytes: [UInt8], afterName nameEnd: Int) -> Int {
        var end = nameEnd
        var index = skippingIgnored(in: bytes, from: end)
        if index < bytes.count, bytes[index] == UInt8(ascii: "(") {
            end = afterParentheses(in: bytes, from: index)
            index = skippingIgnored(in: bytes, from: end)
        }
        while index < bytes.count, bytes[index] == UInt8(ascii: "@") {
            index += 1
            while index < bytes.count, isNameByte(bytes[index]) {
                index += 1
            }
            end = index
            index = skippingIgnored(in: bytes, from: end)
            if index < bytes.count, bytes[index] == UInt8(ascii: "(") {
                end = afterParentheses(in: bytes, from: index)
                index = skippingIgnored(in: bytes, from: end)
            }
        }
        return end
    }

    /// Gives the offset after the white space, the commas and the comments from an offset.
    static func skippingIgnored(in bytes: [UInt8], from start: Int) -> Int {
        var index = start
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\n"), UInt8(ascii: "\r"), UInt8(ascii: ","),
                0xEF, 0xBB, 0xBF:
                index += 1
            case UInt8(ascii: "#"):
                while index < bytes.count, bytes[index] != UInt8(ascii: "\n"), bytes[index] != UInt8(ascii: "\r") {
                    index += 1
                }
            default:
                return index
            }
        }
        return index
    }

    /// Gives the offset after the `)` that closes the `(` at an offset. A parenthesis in a string, a block string or a
    /// comment does not count; a value holds no other parenthesis.
    private static func afterParentheses(in bytes: [UInt8], from open: Int) -> Int {
        afterBalanced(in: bytes, from: open, open: UInt8(ascii: "("), close: UInt8(ascii: ")"))
    }

    /// Gives the offset after the closer that balances the opener at an offset. A bracket in a string, a block
    /// string or a comment does not count.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes of the document.
    ///   - start: The offset of the opener.
    ///   - opener: The opener, for example `{`.
    ///   - closer: Its closer, for example `}`.
    /// - Returns: The offset after the closer, or the end of the text when nothing balances the opener.
    static func afterBalanced(in bytes: [UInt8], from start: Int, open opener: UInt8, close closer: UInt8) -> Int {
        let open = start
        let quote = UInt8(ascii: "\"")
        func startsBlock(_ index: Int) -> Bool {
            index + 2 < bytes.count && bytes[index] == quote && bytes[index + 1] == quote && bytes[index + 2] == quote
        }
        var depth = 0
        var index = open
        while index < bytes.count {
            let byte = bytes[index]
            if startsBlock(index) {
                index += 3
                while index < bytes.count, !startsBlock(index) {
                    index += bytes[index] == UInt8(ascii: "\\") && startsBlock(index + 1) ? 4 : 1
                }
                index += 3
                continue
            }
            if byte == quote {
                index += 1
                while index < bytes.count, bytes[index] != quote {
                    index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
                }
                index += 1
                continue
            }
            if byte == UInt8(ascii: "#") {
                index = skippingIgnored(in: bytes, from: index)
                continue
            }
            if byte == opener {
                depth += 1
            } else if byte == closer {
                depth -= 1
                if depth == 0 {
                    return index + 1
                }
            }
            index += 1
        }
        return min(index, bytes.count)
    }

    /// Tells if a byte can be part of a name.
    private static func isNameByte(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: "_") || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
            || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
    }
}
