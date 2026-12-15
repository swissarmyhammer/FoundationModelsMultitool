// The search argument of a composed document by another name (forgiving
// tools).
//
// A model names the text to search for with the word it knows: `git {
// commits(query: ...) }` gave 'has no argument "query"' (bench default24b,
// django__django-14915), though `commits` searches the messages by `message`.
// When a field has exactly one String argument named a search word and the
// call gives another search word in its place, the composer writes the
// argument of the field, and the response has a warning that names it.

import FoundationModelsExtras
import GraphQL

/// Writes a search argument by another name as the search argument of its field.
enum SearchArgument {
    /// The code of the warning of a document whose search arguments were renamed.
    static let warningCode = "SEARCH_ARGUMENT_MATCHED"

    /// The words of a text to search for, with no case: the names of a search argument, and the names a call gives
    /// in place of one.
    static let searchWords: Set<String> = [
        "query", "search", "grep", "pattern", "text", "match", "contains", "message", "q",
    ]

    /// The document with the renamed arguments, and each rename.
    struct Outcome {
        /// The text of the document.
        let query: String

        /// Each rename, for example `commits(query → message)`.
        let renames: [String]

        /// The warning of the response that names each rename.
        var warning: ResponseWarning {
            ResponseWarning(
                message: "A search argument had another name, so the run used the search argument of the field: "
                    + "\(renames.joined(separator: ", ")). Use the argument that the field names.",
                code: warningCode)
        }
    }

    /// Gives the document with each search argument by another name renamed to the search argument of its field.
    ///
    /// - Parameters:
    ///   - query: The text of an admitted document.
    ///   - schema: The schema that the document runs on.
    /// - Returns: The document, or `nil` when no argument needs a rename or the text does not parse.
    static func matched(_ query: String, schema: GraphQLSchema) -> Outcome? {
        ArgumentRename.renamed(query, schema: schema, words: searchWords) { definition in
            let searches = definition.args.filter { name, argument in
                searchWords.contains(name.lowercased())
                    && getNamedType(type: argument.type)?.name == GraphQLString.name
            }
            return searches.count == 1 ? searches.keys.first : nil
        }
        .map { renamed in Outcome(query: renamed.query, renames: renamed.renames) }
    }
}
