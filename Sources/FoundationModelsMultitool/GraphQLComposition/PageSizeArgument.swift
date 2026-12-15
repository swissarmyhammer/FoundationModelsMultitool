// The page-size argument of a composed document by another name (forgiving
// tools).
//
// A model names the size of a page with the word it knows: `limit` on a field
// whose argument is `first` gave 'Unknown argument "limit"' (bench default24b,
// django-14752 and django-14787). When a field has exactly one page-size
// argument and the call gives another page-size word in its place, the
// composer writes the argument of the field, and the response has a warning
// that names it. `last` is not such a word: it counts from the end, which a
// field that pages from the start does not do, so it stays an error.

import FoundationModelsExtras
import GraphQL

/// Writes a page-size argument by another name as the page-size argument of its field.
enum PageSizeArgument {
    /// The code of the warning of a document whose page-size arguments were renamed.
    static let warningCode = "PAGE_SIZE_ARGUMENT_MATCHED"

    /// The words of the size of a page, with no case: the names of a page-size argument, and the names a call
    /// gives in place of one.
    static let pageSizeWords: Set<String> = ["first", "limit", "top", "max", "count", "pagesize", "n", "size", "take"]

    /// The document with the renamed arguments, and each rename.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// Each rename, for example `notes.list(limit → first)`.
        let renames: [String]

        /// The warning of the response that names each rename.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "A page-size argument had another name, so the run used the page-size argument of the "
                    + "field: \(renames.joined(separator: ", ")). Use the argument that the field names.",
                code: warningCode)
        }
    }

    /// Gives the document with each page-size argument by another name renamed to the page-size argument of its
    /// field.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document, or `nil` when no argument needs a rename or the text does not parse.
    static func matched(_ query: String, schema: GraphQLSchema) -> Outcome? {
        guard let document = try? parse(source: query) else {
            return nil
        }
        var edits: [(start: Int, end: Int, text: String, note: String)] = []
        ArgumentValueWalk.walkFields(document, schema: schema) { field, definition in
            let pageSizes = definition.args.filter { name, argument in
                pageSizeWords.contains(name.lowercased())
                    && getNamedType(type: argument.type)?.name == GraphQLInt.name
            }
            guard pageSizes.count == 1, let pageSize = pageSizes.keys.first,
                !field.arguments.contains(where: { $0.name.value == pageSize })
            else {
                return
            }
            let given = field.arguments.filter { argument in
                pageSizeWords.contains(argument.name.value.lowercased()) && definition.args[argument.name.value] == nil
            }
            guard given.count == 1, let argument = given.first, let location = argument.name.loc else {
                return
            }
            edits.append(
                (location.start, location.end, pageSize, "\(field.name.value)(\(argument.name.value) → \(pageSize))"))
        }
        guard !edits.isEmpty else {
            return nil
        }
        var bytes = Array(query.utf8)
        for edit in edits.sorted(by: { lhs, rhs in lhs.start > rhs.start }) {
            bytes.replaceSubrange(edit.start..<edit.end, with: Array(edit.text.utf8))
        }
        return Outcome(
            query: String(decoding: bytes, as: UTF8.self),
            renames: edits.sorted { lhs, rhs in lhs.start < rhs.start }.map(\.note))
    }
}
