import FoundationModelsExtras

// MARK: - The page of a list that fits in the room of the model
//
// Each list gives pages of 10 items with a cursor: the decision of the user of
// 2026-12-07 (card `01M988B2M8R3ZCWRV2Z9W21DQJ`). A call that a host mounts
// directly has a text budget. When the page does not fit in it, the page has
// the first items that fit, and the cursor of the page names the first item
// that was cut. This file is the one function for that choice, thus each list
// cuts its page in the same way.
//
// The search is the search of `SessionsToolPageText` (the lists of the
// `sessions` tool): the number of items doubles until a page does not fit, and
// the search then divides the range. Thus a long page does not make a count of
// each of its shorter pages.

extension ModelTextRoom {

    /// Each step of the search of a page doubles the number of items, until a
    /// page does not fit, and then divides the range by this number.
    private static let pageSearchFactor = 2

    /// Gives the form of one page of a list that a model reads: the whole page
    /// when it fits, else the page with the first items that fit.
    ///
    /// The page has at least one item, also when that item alone does not
    /// fit: each call then moves on by one item, and the cut of the answer of
    /// the call shows the rest. A host with no budget, and a call of a
    /// snippet, get the whole page.
    ///
    /// - Parameters:
    ///   - whole: The page with each of its `count` items.
    ///   - count: The number of the items of `whole`.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - text: The text of a page that the model reads.
    ///   - page: Makes the page with the first items, from their number. Its
    ///     cursor names the first item that it does not hold.
    /// - Returns: The page for the model.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    static func fitPage<Page>(
        _ whole: Page,
        count: Int,
        in budget: ModelTextBudget?,
        text: (Page) -> String,
        page: (Int) -> Page
    ) async throws -> Page {
        try await fit(whole, in: budget) { room in
            guard count > 1, try await !room.holds(text(whole)) else { return whole }
            return page(try await room.fittingCount(upTo: count) { try await room.holds(text(page($0))) })
        }
    }

    /// The largest number of the first items whose page fits, from 1 up to
    /// `count`, when the page of `count` items does not fit.
    ///
    /// - Parameters:
    ///   - count: The number of the items. The page of this number does not
    ///     fit.
    ///   - fits: Tells if the page of a number of the first items fits.
    /// - Returns: The number, at least 1.
    /// - Throws: The error of `fits`.
    private func fittingCount(upTo count: Int, fits: (Int) async throws -> Bool) async throws -> Int {
        var fitting = 1
        var tooMany = count
        var isDoubling = true
        while fitting + 1 < tooMany {
            let candidate =
                isDoubling
                ? min(fitting * Self.pageSearchFactor, tooMany - 1)
                : fitting + (tooMany - fitting) / Self.pageSearchFactor
            if try await fits(candidate) {
                fitting = candidate
            } else {
                tooMany = candidate
                isDoubling = false
            }
        }
        return fitting
    }
}
