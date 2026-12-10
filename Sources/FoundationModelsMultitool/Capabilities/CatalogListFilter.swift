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

    /// The general forms of the query syntax: each list can match them. A
    /// form names no key: `is:<key>` is the form, and a concrete term such as
    /// `is:read` names its key. They are terms of `SearchQuery.syntaxSummary`
    /// of the metadata registry, and a test keeps them so.
    static let generalTerms = ["word", "\"two words\"", "<key>:<value>", "is:<key>", "not:<key>"]

    /// The term of the id: it names the key `id`, and each item has an id.
    static let idTerm = "^<id>"

    /// The operators of the query syntax, as `SearchQuery.syntaxSummary` names
    /// them.
    static let operators = ["a b", "a && b", "a || b", "!a", "-a", "( a b )"]

    /// The terms and the rule of the query syntax that belong to one key.
    struct KeySyntax: Sendable {
        /// The key.
        let key: String

        /// The terms that name the key.
        let terms: [String]

        /// The rule of the values of the key, or `nil` for none.
        let rule: String?
    }

    /// The rule of a space in a query, as `SearchQuery.syntaxSummary` says it.
    static let spaceRule = "A space is \"and\"."

    /// The rule of a date in a query, as `SearchQuery.syntaxSummary` says it.
    static let dateRule = "A date is YYYY-MM-DD."

    /// The syntax of each key that has terms of its own. The text of a list
    /// has the terms and the rule of a row only when the items of the list
    /// have its key. The rule of `tags` is the rule of `TagKey` of
    /// FoundationModelsExtras, as `SearchQuery.syntaxSummary` says it.
    static let keySyntax = [
        KeySyntax(
            key: SearchMetadata.Key.tags, terms: ["#<tag>"],
            rule: "In a tag, letter case does not count, and a space, - and _ are the same."),
        KeySyntax(key: SearchMetadata.Key.created, terms: ["created:<date>"], rule: nil),
        KeySyntax(
            key: SearchMetadata.Key.updated, terms: ["updated:<date>", "after:<date>", "before:<date>"], rule: nil),
    ]

    /// The text of the query syntax of the `filter` of one list, made from the
    /// keys that the items of that list give. So the text names only terms
    /// that an item of the list can match, and it names each key.
    ///
    /// The text names a term with a sigil or a date only when the items have
    /// its key (``keySyntax``). It never names `@<moniker or id>`: no item of
    /// a list here has a cross reference. The terms, the operators and the
    /// rules are those of `SearchQuery.syntaxSummary` of the metadata
    /// registry. The text adds the list of the keys, and has the date rule
    /// only for a list with a date key.
    ///
    /// - Parameters:
    ///   - keys: The keys of the items whose values are not dates.
    ///   - dateKeys: The keys of the items whose values are dates.
    /// - Returns: The text, with each term and each key as code.
    static func syntaxText(keys: [String], dateKeys: [String] = []) -> String {
        let allKeys = keys + dateKeys
        let rows = keySyntax.filter { allKeys.contains($0.key) }
        let terms = generalTerms + [idTerm] + rows.flatMap(\.terms)
        let rules = [spaceRule] + (dateKeys.isEmpty ? [] : [dateRule]) + rows.compactMap(\.rule)
        return "Terms: \(code(of: terms)). Keys: \(code(of: allKeys)). Operators: \(code(of: operators)). "
            + rules.joined(separator: " ")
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
