// The id argument of a composed document by another name (forgiving tools).
//
// A model addresses a file by its path and a commit by its ref: `files {
// show(path: ...) }` gave 'FilesQuery.show has no argument "path"' (bench
// default24b, django__django-14855), though the id of a file is its path.
// When a field has an `id` argument and the call gives exactly one of path,
// file, filePath, ref or sha in its place, the composer writes `id`, and the
// response has a warning that names it.

import FoundationModelsExtras
import GraphQL

/// Writes an id argument by another name as the `id` argument of its field.
enum IDArgument {
    /// The code of the warning of a document whose id arguments were renamed.
    static let warningCode = "ID_ARGUMENT_MATCHED"

    /// The name of the id argument.
    static let idArgument = "id"

    /// The words, with no case, that a call gives in place of `id`.
    static let idWords: Set<String> = ["path", "file", "filepath", "ref", "sha"]

    /// The document with the renamed arguments, and each rename.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// Each rename, for example `show(path → id)`.
        let renames: [String]

        /// The warning of the response that names each rename.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "An id argument had another name, so the run used the id argument of the field: "
                    + "\(renames.joined(separator: ", ")). Use the argument that the field names.",
                code: warningCode)
        }
    }

    /// Gives the document with each id argument by another name renamed to `id`.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document, or `nil` when no argument needs a rename or the text does not parse.
    static func matched(_ query: String, schema: GraphQLSchema) -> Outcome? {
        ArgumentRename.renamed(query, schema: schema, words: idWords) { definition in
            definition.args[idArgument] == nil ? nil : idArgument
        }
        .map { renamed in Outcome(query: renamed.query, renames: renamed.renames) }
    }
}
