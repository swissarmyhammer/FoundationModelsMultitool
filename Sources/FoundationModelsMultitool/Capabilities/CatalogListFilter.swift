// The filter of a catalog list: each catalog `list` takes `filter`, a query in
// the one query syntax of the metadata registry. A list in memory, as the list
// of the `mcpServers` tool and endpoint, gives its pages with
// `SearchQuery.listPage` of the registry, which parses the filter, tests each
// item and puts the filter in the identity of the list (QUERY.md of the
// registry, "A list with a filter").
//
// This file holds what a package still needs beside `listPage`: the name of
// the argument, and the text of a filter as `listPage` reads it. Extras will
// give the name as `PageList.filterArgument` (the registry and Extras agreed
// it, 2026-12-07); the swap is a rename.

import Foundation

/// The parts of the filter of a catalog list that a package needs beside
/// `SearchQuery.listPage` of the registry.
enum CatalogListFilter {
    /// The name of the argument of the filter, the same in the tool and in the
    /// endpoint. Extras: `PageList.filterArgument`.
    static let filterArgument = "filter"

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
