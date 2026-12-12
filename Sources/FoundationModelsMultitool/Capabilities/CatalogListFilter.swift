// The filter of a catalog list: each catalog `list` takes `filter`, a query in
// the one query syntax of the metadata registry. A list in memory, as the list
// of the `mcpServers` tool and endpoint, gives its pages with
// `SearchQuery.listPage` of the registry, which parses the filter, tests each
// item and puts the filter in the identity of the list (QUERY.md of the
// registry, "A list with a filter"). The name of the argument is
// `PageList.filterArgument` of FoundationModelsExtras.
//
// This file holds what a package still needs beside `listPage`: the text of a
// filter as `listPage` reads it, and the text of its refusals. The text of the
// syntax of one list is `SearchQuery.syntaxText(keys:dateKeys:)` of the
// registry, made from the keys of the items of the list.

import Foundation

/// The part of the filter of a catalog list that a package needs beside
/// `SearchQuery.listPage` of the registry.
enum CatalogListFilter {
    /// The refusals of the `filter` of a list, for the description of the
    /// argument: the codes of `SearchQuery.listPage`.
    static let refusalText =
        "INVALID_QUERY for a filter that does not parse, INVALID_CURSOR for a cursor of another filter. "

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
