// The filter of a catalog list: each catalog `list` takes `filter`, a query in
// the one query syntax of the metadata registry. A list in memory, as the list
// of the `mcpServers` tool and endpoint, gives its pages with
// `SearchQuery.listPage` of the registry, which parses the filter, tests each
// item and puts the filter in the identity of the list (QUERY.md of the
// registry, "A list with a filter"). The name of the argument is
// `PageList.filterArgument` of FoundationModelsExtras.
//
// This file holds what a package still needs beside `listPage`: the text of a
// filter as `listPage` reads it, the text of its refusals, and the text of the
// syntax of one list, made from the keys of its items.

import Foundation
import FoundationModelsMetadataRegistry

/// The part of the filter of a catalog list that a package needs beside
/// `SearchQuery.listPage` of the registry.
enum CatalogListFilter {
    /// The refusals of the `filter` of a list, for the description of the
    /// argument: the codes of `SearchQuery.listPage`.
    static let refusalText =
        "INVALID_QUERY for a filter that does not parse, INVALID_CURSOR for a cursor of another filter. "

    /// The terms of the query syntax that each list can match: they name no
    /// key of an item. Each item has an id, so `^<id>` is one of them.
    private static let generalTerms = ["word", "\"two words\"", "^<id>", "<key>:<value>", "is:<key>", "not:<key>"]

    /// The operators of the query syntax.
    private static let operators = ["a b", "a && b", "a || b", "!a", "-a", "( a b )"]

    /// The terms of the query syntax that name the key `tags`.
    private static let tagTerms = ["#<tag>"]

    /// The terms of the query syntax that name the key `created`.
    private static let createdTerms = ["created:<date>"]

    /// The terms of the query syntax that name the key `updated`.
    private static let updatedTerms = ["updated:<date>", "after:<date>", "before:<date>"]

    /// The rule of a tag in a query: the rule of `TagKey` of
    /// FoundationModelsExtras, as `SearchQuery.syntaxSummary` says it.
    private static let tagRule = "In a tag, letter case does not count, and a space, - and _ are the same."

    /// The text of the query syntax of the `filter` of one list, made from the
    /// keys that the items of that list give. So the text names only terms
    /// that an item of the list can match, and it names each key.
    ///
    /// The text names a term with a sigil or a date only when the items have
    /// its key: `#<tag>` for `tags`, `created:<date>` for `created`, and
    /// `updated:<date>`, `after:<date>` and `before:<date>` for `updated`. It
    /// never names `@<moniker or id>`: no item of a list here has a cross
    /// reference. The rest of the text is the text of
    /// `SearchQuery.syntaxSummary` of the metadata registry.
    ///
    /// - Parameters:
    ///   - keys: The keys of the items whose values are not dates.
    ///   - dateKeys: The keys of the items whose values are dates.
    /// - Returns: The text, with each term and each key as code.
    static func syntaxText(keys: [String], dateKeys: [String] = []) -> String {
        let allKeys = keys + dateKeys
        let terms =
            generalTerms + (allKeys.contains(SearchMetadata.Key.tags) ? tagTerms : [])
            + (dateKeys.contains(SearchMetadata.Key.created) ? createdTerms : [])
            + (dateKeys.contains(SearchMetadata.Key.updated) ? updatedTerms : [])
        let dateSentence = dateKeys.isEmpty ? "" : " A date is YYYY-MM-DD."
        let tagSentence = allKeys.contains(SearchMetadata.Key.tags) ? " " + tagRule : ""
        return "Terms: \(code(of: terms)). Keys: \(code(of: allKeys)). Operators: \(code(of: operators)). "
            + "A space is \"and\"." + dateSentence + tagSentence
    }

    /// The texts, each one as code, in one line.
    ///
    /// - Parameter texts: The texts.
    /// - Returns: The line.
    private static func code(of texts: [String]) -> String {
        texts.map { "`\($0)`" }.joined(separator: ", ")
    }

    /// The text of a filter as `SearchQuery.listPage` reads it: trimmed at the
    /// ends, and `nil` for a filter that is `nil` or blank. So `nil` and a blank
    /// filter are one list, and no filter.
    ///
    /// - Parameter filter: The filter of the call, or `nil`.
    /// - Returns: The text, or `nil` for no filter.
    static func text(of filter: String?) -> String? {
        guard let text = filter?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }
}
