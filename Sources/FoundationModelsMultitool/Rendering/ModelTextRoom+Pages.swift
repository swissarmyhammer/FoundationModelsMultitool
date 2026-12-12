import FoundationModelsExtras

// MARK: - The page of a list that fits in the room of the model
//
// Each list gives pages of `ListPaging.defaultSize` items with a cursor (card
// `01M988B2M8R3ZCWRV2Z9W21DQJ`). A call that a host mounts
// directly has a text budget. When the page does not fit in it, the page has
// the first items that fit, and the cursor of the page names the first item
// that was cut. When the first item alone does not fit, the page has that one
// item, and the one cut of this package (``ModelTextRoom/fitting(_:completing:)``)
// cuts its long text with a mark. This file is the one function for that
// choice, thus each list cuts its page in the same way.
//
// The search is the search of `SessionsToolPageText` (the lists of the
// `sessions` tool): the number of items doubles until a page does not fit, and
// the search then divides the range. Thus a long page does not make a count of
// each of its shorter pages.

extension ModelTextRoom {

    /// Each step of the search of a page doubles the number of items, until a
    /// page does not fit, and then divides the range by this number.
    private static let pageSearchFactor = 2

    /// The texts of a page that the one cut can cut when the page does not
    /// fit, and the page with the texts that fit.
    struct PageCut<Page: Sendable>: Sendable {
        /// The texts that the cut can cut, the most important text first. At
        /// most two (``ModelTextRoom/fitting(_:completing:)``).
        let parts: @Sendable (Page) -> [Part]

        /// Makes the page with one text for each part.
        let showing: @Sendable (Page, [Fitted]) -> Page
    }

    /// Gives the form of one page of a list that a model reads: the whole page
    /// when it fits, else the page with the first items that fit.
    ///
    /// The page has at least one item, also when that item alone does not
    /// fit: each call then moves on by one item, and the texts of `cut` of
    /// that page are cut with a mark. A page with no item that does not fit
    /// gets the same cut. A host with no budget, and a call of a snippet, get
    /// the whole page.
    ///
    /// - Parameters:
    ///   - whole: The page with each of its `count` items.
    ///   - count: The number of the items of `whole`.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - text: The text of a page that the model reads.
    ///   - cut: The texts of a page that the cut can cut.
    ///   - page: Makes the page with the first items, from their number. Its
    ///     cursor names the first item that it does not hold.
    /// - Returns: The page for the model.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    static func fitPage<Page: Sendable>(
        _ whole: Page,
        count: Int,
        in budget: ModelTextBudget?,
        text: @escaping @Sendable (Page) -> String,
        cut: PageCut<Page>,
        page: (Int) -> Page
    ) async throws -> Page {
        try await fit(whole, in: budget) { room in
            guard try await !room.holds(text(whole)) else { return whole }
            let shorter =
                count > 1 ? page(try await room.fittingCount(upTo: count) { try await room.holds(text(page($0))) }) : whole
            guard try await !room.holds(text(shorter)) else { return shorter }
            let texts = try await room.fitting(cut.parts(shorter)) { texts in text(cut.showing(shorter, texts)) }
            return cut.showing(shorter, texts)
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
        max(1, try await largestFittingCount(upTo: count - 1, fits: fits))
    }

    /// The largest number of items, from 0 up to `count`, whose text fits.
    ///
    /// The number of items doubles until a text does not fit, and the search
    /// then divides the range. Thus an output of a million lines costs the
    /// reads of the lines that fit, not the reads of each shorter text. The
    /// text of each number grows with the number.
    ///
    /// - Parameters:
    ///   - count: The most items there are.
    ///   - fits: Tells if the text of a number of items fits.
    /// - Returns: The number. It is 0 when not even one item fits.
    /// - Throws: The error of `fits`.
    private func largestFittingCount(upTo count: Int, fits: (Int) async throws -> Bool) async throws -> Int {
        var fitting = 0
        var tooMany = count + 1
        var isDoubling = true
        while fitting + 1 < tooMany {
            let candidate =
                isDoubling
                ? min(max(fitting * Self.pageSearchFactor, 1), tooMany - 1)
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

    /// Gives how many of the last items of a list a text can show: all of
    /// them when the room is not known, else the most that fit.
    ///
    /// The tail of an output is the part that a command ends with, thus the
    /// shown items are the last ones. The text of a number of items is made by
    /// the caller, who reads only those items.
    ///
    /// - Parameters:
    ///   - total: The number of the items of the list.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - text: Makes the text of a report with the last items of that
    ///     number.
    /// - Returns: The number of the last items to show, from 0 to `total`.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    static func fittingTailCount(
        of total: Int, in budget: ModelTextBudget?, text: @escaping @Sendable (Int) async -> String
    ) async throws -> Int {
        try await fit(total, in: budget) { room in
            try await room.largestFittingCount(upTo: total) { try await room.holds(await text($0)) }
        }
    }
}
