// The filter of a catalog list that the store cuts into pages, and not
// `SearchQuery.listPage` of the registry: `list sessions`, whose directory
// gives the pages. A list in memory calls `SearchQuery.listPage`, which parses
// the filter, tests each item and puts the filter in the identity of the list
// (QUERY.md of the registry, "A list with a filter").
//
// Extras will give the public form of these pieces (the registry and Extras
// agreed it, 2026-12-07). Each stand-in here has the same parameters and the
// same text, so the swap is a rename:
//
// - ``CatalogListFilter/filterArgument`` is `PageList.filterArgument`;
// - ``CatalogListFilter/list(_:filter:parts:)`` is
//   `PageList(_ name: String, filter: String?, parts: [String] = [])`;
// - ``CatalogListFilter/after(_:in:)`` is
//   `PageRequest.after(in: PageList) throws(PageError) -> PageCursor?`.

import Foundation
import FoundationModelsExtras

/// The stand-ins of the coming Extras API of a list with a filter.
enum CatalogListFilter {
    /// The name of the argument of the filter, the same in the tool and in the
    /// endpoint. Extras: `PageList.filterArgument`.
    static let filterArgument = "filter"

    /// The identity of a list with a filter, for its cursors. Extras:
    /// `PageList(_ name: String, filter: String?, parts: [String] = [])`.
    ///
    /// The filter gives the part `filter=<text>`, with the text trimmed at the
    /// ends, after `parts`; a filter that is `nil` or blank gives no part. So
    /// `nil` and a blank filter are one list. This is the form of
    /// `SearchQuery.listPage` of the registry (main 1d610fb).
    ///
    /// - Parameters:
    ///   - name: The name of the list, for example `sessions`.
    ///   - filter: The text of the filter, or `nil` for no filter.
    ///   - parts: Each other value that changes the set or the order of the
    ///     items. The default has none.
    /// - Returns: The identity.
    static func list(_ name: String, filter: String?, parts: [String] = []) -> PageList {
        let text = SessionsToolInput.nonBlank(filter)
        return PageList(name, parts: parts + (text.map { text in ["\(filterArgument)=\(text)"] } ?? []))
    }

    /// The cursor of a request, when it is a cursor of `list`, for a store that
    /// cuts its own pages. Extras: `PageRequest.after(in: PageList)
    /// throws(PageError) -> PageCursor?`. `ListPaging.page` does the same check
    /// itself.
    ///
    /// - Parameters:
    ///   - request: The size and the cursor of the call.
    ///   - list: The identity of the list.
    /// - Returns: The cursor, or `nil` for the first page.
    /// - Throws: `PageError.invalidCursor` for a cursor of another list.
    static func after(_ request: PageRequest, in list: PageList) throws(PageError) -> PageCursor? {
        guard request.after.map({ cursor in cursor.list == list.key }) ?? true else {
            throw .invalidCursor
        }
        return request.after
    }
}
