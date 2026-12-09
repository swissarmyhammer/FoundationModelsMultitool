// `GlobPageHeap` — the bounded page that the walk of a glob keeps.
//
// A glob page once kept each match of the walk, sorted each match, and cut
// one page. The heap keeps only the best matches past the cursor of the
// page, thus the matches that one page holds grow with the page and not
// with the tree. The page is the same as the page of `ListPaging.page` over
// the whole sorted list: the same paths, order, `nextCursor` and `total`,
// and the same page errors.

import FoundationModelsExtras

/// The best matches of one glob page past its cursor, kept while the walk
/// runs.
///
/// The walk offers each match (``offer(_:)``). The heap counts each match for
/// ``total``, drops a match that comes before the cursor of the page or at
/// it, and keeps the best ``capacity`` matches after the cursor in the order
/// of the page: the newest modification first, and for one modification
/// time, the path in descending order (the order of
/// ``GlobEngine/newestFirst`` and of the page cursor). The capacity is the
/// page size plus one: the extra match tells that a next page follows.
///
/// The matches are a min-heap on the order of the page: the root is the kept
/// match that comes last in the page, thus a better match replaces it in
/// logarithmic time. Thus one page holds at most `first` + 1 matches at any
/// time.
struct GlobPageHeap {
    /// The size of the page and the cursor of the page before.
    private let request: PageRequest

    /// The most matches that the heap keeps: the page size plus one, or
    /// `Int.max` for a page size of `Int.max`.
    private let capacity: Int

    /// The number of matches of the whole list, before and after the cursor.
    private(set) var total = 0

    /// The kept matches, as a min-heap on ``GlobEngine/Match/rank``.
    private var kept: [GlobEngine.Match] = []

    /// Makes an empty heap for one page.
    ///
    /// - Parameter request: the size of the page and the cursor of the page
    ///   before.
    init(request: PageRequest) {
        self.request = request
        let (sum, overflow) = request.size.addingReportingOverflow(1)
        capacity = overflow ? Int.max : sum
    }

    /// The number of matches that the heap holds now.
    var heldCount: Int {
        kept.count
    }

    /// Counts a match, and keeps it when it is one of the best matches after
    /// the cursor.
    ///
    /// - Parameter match: a match of the walk.
    mutating func offer(_ match: GlobEngine.Match) {
        total += 1
        guard isPastCursor(match) else { return }
        guard kept.count == capacity else {
            kept.append(match)
            siftUp(from: kept.count - 1)
            return
        }
        guard let worst = kept.first, match.rank > worst.rank else { return }
        kept[0] = match
        siftDown(from: 0)
    }

    /// Gives the page of the kept matches.
    ///
    /// The cursor checks are those of `ListPaging.page`: a cursor of another
    /// list, a cursor with no order value, and a cursor whose order value is
    /// not an integer while the list has a match each give
    /// ``PageError/invalidCursor``.
    ///
    /// - Parameters:
    ///   - pattern: the glob pattern of the search.
    ///   - list: the identity of the list, which the cursor must name.
    /// - Returns: the page, with the total of the whole list.
    /// - Throws: ``PageError/invalidCursor`` for a cursor that does not fit
    ///   the list.
    func matches(pattern: String, list: PageList) throws(PageError) -> GlobMatches {
        if let cursor = try request.after(in: list) {
            guard let value = cursor.orderValue, total == 0 || value.isInteger else { throw .invalidCursor }
        }
        let sorted = kept.sorted { lhs, rhs in lhs.rank > rhs.rank }
        let page = try ListPaging.page(
            of: sorted, id: \.resultPath, order: GlobEngine.newestFirst,
            request: PageRequest(size: request.size, cursor: nil), list: list)
        return GlobMatches(
            pattern: pattern, files: page.items.map(\.resultPath), total: total, nextCursor: page.nextCursor)
    }

    // MARK: Order

    /// Whether a match comes after the cursor of the page, or `true` with no
    /// cursor. A cursor with no order value keeps no match: its page is an
    /// error.
    ///
    /// - Parameter match: a match of the walk.
    /// - Returns: whether the page can hold the match.
    private func isPastCursor(_ match: GlobEngine.Match) -> Bool {
        guard let cursor = request.after else { return true }
        guard let value = cursor.orderValue else { return false }
        return (PageOrderValue.integer(match.modificationMilliseconds), match.resultPath) < (value, cursor.id)
    }

    // MARK: Heap

    /// The number of children of a node of the heap: the heap is binary.
    private static let childCount = 2

    /// The index of the parent of a heap index.
    ///
    /// - Parameter index: an index above 0.
    /// - Returns: the index of its parent.
    private static func parent(of index: Int) -> Int {
        (index - 1) / childCount
    }

    /// Moves the match at an index up until its parent comes after it in the
    /// page.
    ///
    /// - Parameter start: the index of the match to move.
    private mutating func siftUp(from start: Int) {
        var index = start
        while index > 0 {
            let parent = Self.parent(of: index)
            guard kept[index].rank < kept[parent].rank else { return }
            kept.swapAt(index, parent)
            index = parent
        }
    }

    /// Moves the match at an index down until each child comes before it in
    /// the page.
    ///
    /// - Parameter start: the index of the match to move.
    private mutating func siftDown(from start: Int) {
        var index = start
        while true {
            var smallest = index
            for child in Self.childCount * index + 1...Self.childCount * index + Self.childCount
            where child < kept.count && kept[child].rank < kept[smallest].rank {
                smallest = child
            }
            guard smallest != index else { return }
            kept.swapAt(index, smallest)
            index = smallest
        }
    }
}

extension PageOrderValue {
    /// Whether the value is an integer, the kind of the order value of a
    /// glob match.
    ///
    /// `ListPaging.page` compares the kinds of two values with
    /// `hasSameKind(as:)`, but Extras keeps that function internal, thus this
    /// module cannot call it. The glob list has one kind of value only, so
    /// this check of the one kind gives the same answer.
    fileprivate var isInteger: Bool {
        if case .integer = self { return true }
        return false
    }
}
