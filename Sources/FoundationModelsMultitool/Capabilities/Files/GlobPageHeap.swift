// `GlobPageHeap` — the bounded page that the walk of a glob keeps.
//
// A glob page once kept each match of the walk, sorted each match, and cut
// one page. The heap keeps only the best matches past the cursor of the
// page, thus the matches that one page holds grow with the page and not
// with the tree. The page is a cut of the whole list in a total order: the
// same paths, order, `nextCursor` and `total` as a sort of the whole list,
// and the page errors of `ListPaging.page`. A match that has the time and
// the path of a match before it is a copy with its own place in the order,
// thus a page boundary between two copies skips and repeats no match.

import FoundationModelsExtras

/// The best matches of one glob page past its cursor, kept while the walk
/// runs.
///
/// The walk offers each match (``offer(_:)``). The heap counts each match for
/// ``total``, drops a match that comes before the cursor of the page or at
/// it, and keeps the best ``capacity`` matches after the cursor in the order
/// of the page: the newest modification first; for one modification time,
/// the path in descending order; and for one time and one path, the copy
/// number in ascending order. The capacity is the page size plus one: the
/// extra match tells that a next page follows.
///
/// **The copies of one match.** Two matches with the same time and the same
/// path are copies: the page shows the same text for each. The first copy
/// has the copy number 0, and each next copy has the next number. The id of
/// the page cursor is the path for copy 0, and the path, a NUL character and
/// the copy number for each other copy (``pageID(path:copy:)``). Thus the
/// cursor tells the copies apart, and a page boundary between two copies
/// skips and repeats no match. The copies are the same on the page, thus
/// the heap gives each copy its number in the order of the walk.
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

    /// The place of the cursor of the page before, or `nil` with no cursor
    /// and with a cursor that is not a cursor of a glob page.
    private let cursorPlace: CursorPlace?

    /// The number of the matches of the walk until now that have the time and
    /// the path of the cursor.
    private var copiesAtCursor = 0

    /// Makes an empty heap for one page.
    ///
    /// - Parameter request: the size of the page and the cursor of the page
    ///   before.
    init(request: PageRequest) {
        self.request = request
        let (sum, overflow) = request.size.addingReportingOverflow(1)
        capacity = overflow ? Int.max : sum
        cursorPlace = request.after.flatMap(CursorPlace.init(cursor:))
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
    /// ``PageError/invalidCursor``. A cursor whose id has a NUL character and
    /// no copy number of 1 or more after it also gives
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
            guard let value = cursor.orderValue, cursorPlace != nil, total == 0 || value.isInteger else {
                throw .invalidCursor
            }
        }
        let page = Array(kept.sorted { lhs, rhs in lhs.rank > rhs.rank }.prefix(request.size))
        let cursors = Self.cursors(after: page, copiesBefore: copiesBeforeCursor, list: list)
        return GlobMatches(
            pattern: pattern, files: page.map(\.resultPath), total: total,
            nextCursor: kept.count > request.size ? cursors.last : nil, cursors: cursors)
    }

    /// The copies of a match that the pages before the cursor gave: the copies
    /// up to the copy of the cursor when the cursor has the time and the path
    /// of the match, and none in each other case.
    ///
    /// - Parameter match: the match.
    /// - Returns: the number of copies.
    private func copiesBeforeCursor(of match: GlobEngine.Match) -> Int {
        cursorPlace.map { place in place.holds(match) ? place.copy + 1 : 0 } ?? 0
    }

    /// The cursor after each match of a page.
    ///
    /// The copies of one match in the page come after the copies on the pages
    /// before, so the copy number of a match is the copies before the cursor
    /// and the copies of the page up to it.
    ///
    /// - Parameters:
    ///   - page: the matches of the page, in the order of the page.
    ///   - copiesBefore: gives the copies of a match on the pages before.
    ///   - list: the identity of the list, which each cursor names.
    /// - Returns: the cursors, one for each match, in the same order.
    private static func cursors(
        after page: [GlobEngine.Match], copiesBefore: (GlobEngine.Match) -> Int, list: PageList
    ) -> [String] {
        var copiesInPage = 0
        return page.indices.map { index in
            let match = page[index]
            copiesInPage = index > 0 && page[index - 1].rank == match.rank ? copiesInPage + 1 : 1
            return PageCursor(
                id: pageID(path: match.resultPath, copy: copiesBefore(match) + copiesInPage - 1),
                orderValue: .integer(match.modificationMilliseconds), list: list.key
            ).text
        }
    }

    // MARK: Page ids

    /// The character between the path and the copy number in the id of a
    /// copy. A path cannot hold it: POSIX.1-2017, Base Definitions, 3.170
    /// "Filename", does not let a file name hold the null byte.
    private static let copySeparator: Character = "\u{0}"

    /// The id of a match in a page cursor.
    ///
    /// - Parameters:
    ///   - path: the path of the match.
    ///   - copy: the copy number of the match.
    /// - Returns: the path for copy 0, else the path, ``copySeparator`` and
    ///   the copy number.
    static func pageID(path: String, copy: Int) -> String {
        copy == 0 ? path : path + String(copySeparator) + String(copy)
    }

    /// The place of a page cursor in the order of the page: the time, the
    /// path and the copy number of the last match of the page before.
    private struct CursorPlace {
        /// The order value of the cursor.
        let value: PageOrderValue

        /// The path of the cursor.
        let path: String

        /// The copy number of the cursor.
        let copy: Int

        /// Reads the place of a cursor, or gives `nil` for a cursor that is
        /// not a cursor of a glob page: a cursor with no order value, or an
        /// id with a NUL character and no copy number of 1 or more after it.
        ///
        /// - Parameter cursor: the cursor of the page before.
        init?(cursor: PageCursor) {
            guard let value = cursor.orderValue else { return nil }
            let parts = cursor.id.split(
                separator: GlobPageHeap.copySeparator, maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count > 1 else {
                self.init(value: value, path: cursor.id, copy: 0)
                return
            }
            guard let copy = Int(parts[1]), copy > 0 else { return nil }
            self.init(value: value, path: String(parts[0]), copy: copy)
        }

        /// Makes a place.
        ///
        /// - Parameters:
        ///   - value: the order value of the cursor.
        ///   - path: the path of the cursor.
        ///   - copy: the copy number of the cursor.
        private init(value: PageOrderValue, path: String, copy: Int) {
            self.value = value
            self.path = path
            self.copy = copy
        }

        /// Whether a match has the time and the path of the cursor.
        ///
        /// - Parameter match: a match of the walk.
        /// - Returns: `true` for a copy of the match of the cursor.
        func holds(_ match: GlobEngine.Match) -> Bool {
            value == .integer(match.modificationMilliseconds) && path == match.resultPath
        }

        /// Whether a match comes before the cursor in the order of the page:
        /// a newer time, or for one time, a greater path.
        ///
        /// - Parameter match: a match of the walk.
        /// - Returns: `true` when the match is on a page before the cursor.
        func follows(_ match: GlobEngine.Match) -> Bool {
            (value, path) < (PageOrderValue.integer(match.modificationMilliseconds), match.resultPath)
        }
    }

    // MARK: Order

    /// Whether a match comes after the cursor of the page, or `true` with no
    /// cursor. A cursor that is not a cursor of a glob page keeps no match:
    /// its page is an error.
    ///
    /// A copy of the match of the cursor gets the next copy number of that
    /// match. It comes after the cursor when its number is greater than the
    /// copy number of the cursor.
    ///
    /// - Parameter match: a match of the walk.
    /// - Returns: whether the page can hold the match.
    private mutating func isPastCursor(_ match: GlobEngine.Match) -> Bool {
        guard request.after != nil else { return true }
        guard let place = cursorPlace else { return false }
        guard place.holds(match) else { return !place.follows(match) }
        copiesAtCursor += 1
        return copiesAtCursor - 1 > place.copy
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
