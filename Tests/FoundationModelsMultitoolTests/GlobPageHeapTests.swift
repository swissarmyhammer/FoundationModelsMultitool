// `GlobPageHeapTests` — the bounded page of the `tools.files.glob` walk.
//
// The walk of a glob keeps only the best matches past the cursor of the page
// in a ``GlobPageHeap``. These tests compare that page with a simple
// reference (sort each match, then cut the page with `ListPaging.page`, the
// path of each glob page before the heap) over many random trees and page
// sizes, and they count the matches that the heap holds at one time. A
// seeded generator makes each tree, thus each run gives the same trees and
// no test reads the clock.

import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool

/// Tests of the bounded page that the glob walk keeps.
@Suite struct GlobPageHeapTests {
    // MARK: Seeded generator

    /// A seeded generator of pseudo-random numbers: SplitMix64, from Steele,
    /// Lea and Flood, "Fast Splittable Pseudorandom Number Generators"
    /// (OOPSLA 2014). The three constants are those of the paper.
    private struct SplitMix64: RandomNumberGenerator {
        /// The golden-ratio step of SplitMix64.
        private static let step: UInt64 = 0x9E37_79B9_7F4A_7C15

        /// The first multiplier of the SplitMix64 mix.
        private static let firstMultiplier: UInt64 = 0xBF58_476D_1CE4_E5B9

        /// The second multiplier of the SplitMix64 mix.
        private static let secondMultiplier: UInt64 = 0x94D0_49BB_1331_11EB

        /// The first shift of the SplitMix64 mix.
        private static let firstShift: UInt64 = 30

        /// The second shift of the SplitMix64 mix.
        private static let secondShift: UInt64 = 27

        /// The third shift of the SplitMix64 mix.
        private static let thirdShift: UInt64 = 31

        /// The state of the generator.
        private var state: UInt64

        /// Makes a generator that starts from a seed.
        ///
        /// - Parameter seed: the first state.
        init(seed: UInt64) {
            state = seed
        }

        /// The next pseudo-random number.
        ///
        /// - Returns: the next 64 bits.
        mutating func next() -> UInt64 {
            state &+= Self.step
            var mixed = state
            mixed = (mixed ^ (mixed >> Self.firstShift)) &* Self.firstMultiplier
            mixed = (mixed ^ (mixed >> Self.secondShift)) &* Self.secondMultiplier
            return mixed ^ (mixed >> Self.thirdShift)
        }
    }

    // MARK: Random trees

    /// The fixed seed of the generator, thus each run makes the same trees.
    private static let seed: UInt64 = 0x676C_6F62_7061_6765

    /// The number of random trees of the comparison. It is a choice of this
    /// test: enough trees for each shape (no match, ties, repeated paths, a
    /// cursor past the end) to come many times, in a run that stays short.
    private static let treeCount = 400

    /// The most matches of one random tree.
    private static let largestTree = 40

    /// The most folder levels above the file of one random path.
    private static let deepestPath = 3

    /// The names of the folders and the files of the random paths. Few names
    /// give many paths that share a folder and many tied paths.
    private static let names = ["a", "b", "c"]

    /// The latest modification time of a random match, in milliseconds. A
    /// small range gives many matches with one modification time.
    private static let latestMilliseconds: Int64 = 6

    /// A modification time before the earliest time of a random match (0),
    /// thus a cursor of it comes after each match of the page order.
    private static let beforeEachMilliseconds: Int64 = -1

    /// The largest small page size of the comparison.
    private static let largestSmallPage = 8

    /// A page size above each random tree, thus one page holds each match.
    private static let pageAboveEachTree = largestTree * 2

    /// The most mismatches that a failed comparison shows.
    private static let shownMismatches = 5

    /// The pattern of each page of the tests.
    private static let pattern = "**/*"

    /// The identity of the list of each page of the tests.
    private static let list = PageList("glob", parts: ["random"])

    /// The identity of another list, for a cursor of another search.
    private static let otherList = PageList("glob", parts: ["other"])

    /// Makes one random path of folders and a file.
    ///
    /// - Parameter generator: the seeded generator.
    /// - Returns: a path such as `a/c/b.txt`.
    private static func randomPath(using generator: inout SplitMix64) -> String {
        let depth = Int.random(in: 0...deepestPath, using: &generator)
        let folders = (0..<depth).map { _ in names.randomElement(using: &generator) ?? "" }
        let file = (names.randomElement(using: &generator) ?? "") + ".txt"
        return (folders + [file]).joined(separator: "/")
    }

    /// Makes the matches of one random tree, in a random walk order. A path
    /// can come two times, as a listing can give it.
    ///
    /// - Parameter generator: the seeded generator.
    /// - Returns: the matches, in the order of a walk.
    private static func randomTree(using generator: inout SplitMix64) -> [GlobEngine.Match] {
        let count = Int.random(in: 0...largestTree, using: &generator)
        return (0..<count).map { _ in
            GlobEngine.Match(
                resultPath: randomPath(using: &generator),
                modificationMilliseconds: Int64.random(in: 0...latestMilliseconds, using: &generator))
        }
    }

    /// Makes a random page size: mostly a small page, sometimes a page above
    /// each tree.
    ///
    /// - Parameter generator: the seeded generator.
    /// - Returns: the page size.
    private static func randomPageSize(using generator: inout SplitMix64) -> Int {
        Bool.random(using: &generator)
            ? Int.random(in: 1...largestSmallPage, using: &generator)
            : pageAboveEachTree
    }

    // MARK: Reference

    /// One page of a glob, as the tests compare it.
    private struct PageSummary: Equatable {
        /// The paths of the page.
        let files: [String]

        /// The count of each match of the whole list.
        let total: Int

        /// The cursor of the next page, or `nil` on the last page.
        let nextCursor: String?
    }

    /// The order of the reference: the newest modification first, and for
    /// one modification time, the path in descending order.
    private static let referenceOrder = PageOrder<GlobEngine.Match>(descending: true) { match in
        .integer(match.modificationMilliseconds)
    }

    /// The reference page: sort each match, then cut the page with
    /// `ListPaging.page`.
    ///
    /// - Parameters:
    ///   - matches: each match, in any order.
    ///   - request: the size of the page and the cursor of the page before.
    /// - Returns: the page, or the error of the page.
    private static func referencePage(
        _ matches: [GlobEngine.Match], request: PageRequest
    ) -> Result<PageSummary, PageError> {
        let sorted = matches.sorted { lhs, rhs in
            lhs.modificationMilliseconds == rhs.modificationMilliseconds
                ? lhs.resultPath > rhs.resultPath
                : lhs.modificationMilliseconds > rhs.modificationMilliseconds
        }
        do throws(PageError) {
            let page = try ListPaging.page(
                of: sorted, id: \.resultPath, order: referenceOrder, request: request, list: list)
            return .success(
                PageSummary(files: page.items.map(\.resultPath), total: sorted.count, nextCursor: page.nextCursor))
        } catch {
            return .failure(error)
        }
    }

    /// The page of the heap: offer each match in the walk order, then cut.
    ///
    /// - Parameters:
    ///   - matches: each match, in the walk order.
    ///   - request: the size of the page and the cursor of the page before.
    /// - Returns: the page, or the error of the page.
    private static func heapPage(
        _ matches: [GlobEngine.Match], request: PageRequest
    ) -> Result<PageSummary, PageError> {
        var heap = GlobPageHeap(request: request)
        for match in matches {
            heap.offer(match)
        }
        do throws(PageError) {
            let page = try heap.matches(pattern: pattern, list: list)
            return .success(PageSummary(files: page.files, total: page.total, nextCursor: page.nextCursor))
        } catch {
            return .failure(error)
        }
    }

    /// Makes the cursor text of a match of the test list, or of another list.
    ///
    /// - Parameters:
    ///   - id: the path of the cursor.
    ///   - value: the order value of the cursor, or `nil` for none.
    ///   - list: the list of the cursor.
    /// - Returns: the text of the cursor.
    private static func cursorText(id: String, value: PageOrderValue?, list: PageList = list) -> String {
        PageCursor(id: id, orderValue: value, list: list.key).text
    }

    /// Makes the cursors of the comparison for one tree: each cursor that the
    /// pages give, and the cursors that no page gives (a cursor between two
    /// matches, past the end, of another kind of value, of no value, and of
    /// another list).
    ///
    /// - Parameters:
    ///   - generator: the seeded generator.
    ///   - matches: the matches of the tree.
    /// - Returns: the cursor texts, with `nil` for the first page.
    private static func cursors(using generator: inout SplitMix64, for matches: [GlobEngine.Match]) -> [String?] {
        let between = cursorText(
            id: randomPath(using: &generator),
            value: .integer(Int64.random(in: 0...latestMilliseconds, using: &generator)))
        let ofMatches = matches.map { match in
            cursorText(id: match.resultPath, value: .integer(match.modificationMilliseconds))
        }
        let pastEachMatch = cursorText(id: "", value: .integer(beforeEachMilliseconds))
        let ofText = cursorText(id: "a.txt", value: .text("a"))
        let ofNoValue = cursorText(id: "a.txt", value: nil)
        let ofOtherList = cursorText(id: "a.txt", value: .integer(latestMilliseconds), list: otherList)
        return [nil, between, pastEachMatch, ofText, ofNoValue, ofOtherList] + ofMatches
    }

    // MARK: Comparison with the reference

    /// For many random trees, page sizes and cursors, the page of the heap is
    /// the page of the reference: the same paths in the same order, the same
    /// total and the same next cursor, or the same error.
    @Test func heapPageIsTheReferencePageForRandomTrees() throws {
        var generator = SplitMix64(seed: Self.seed)
        var mismatches: [String] = []
        for _ in 0..<Self.treeCount {
            let matches = Self.randomTree(using: &generator)
            let size = Self.randomPageSize(using: &generator)
            for cursor in Self.cursors(using: &generator, for: matches) {
                let request = try PageRequest(size: size, cursor: cursor)
                let expected = Self.referencePage(matches, request: request)
                let actual = Self.heapPage(matches.shuffled(using: &generator), request: request)
                if actual != expected {
                    mismatches.append("size \(size), cursor \(cursor ?? "none"): \(actual) != \(expected)")
                }
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(Self.shownMismatches))")
    }

    /// Each page of the chain of next cursors of a random tree is the page of
    /// the reference, from the first page to the last.
    ///
    /// The chain does not always give each match: a match with the path and
    /// the modification time of the last match of a page is after no cursor of
    /// that page. That is the rule of `ListPaging.page`, thus the heap keeps it.
    @Test func pagesOfTheNextCursorsAreTheReferencePages() throws {
        var generator = SplitMix64(seed: Self.seed)
        var mismatches: [String] = []
        for _ in 0..<Self.treeCount {
            let matches = Self.randomTree(using: &generator)
            let size = Int.random(in: 1...Self.largestSmallPage, using: &generator)
            var cursor: String?
            repeat {
                let request = try PageRequest(size: size, cursor: cursor)
                let expected = try Self.referencePage(matches, request: request).get()
                let actual = try Self.heapPage(matches.shuffled(using: &generator), request: request).get()
                if actual != expected {
                    mismatches.append("size \(size), cursor \(cursor ?? "none"): \(actual) != \(expected)")
                }
                cursor = expected.nextCursor
            } while cursor != nil
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(Self.shownMismatches))")
    }

    /// A page size of `Int.max` past a cursor gives each match after the
    /// cursor, and no next cursor.
    @Test func largestPageSizePastACursorGivesTheRest() throws {
        let matches = (0..<Self.largestSmallPage).map { index in
            GlobEngine.Match(resultPath: "f\(index).txt", modificationMilliseconds: Int64(index))
        }
        let newest = try #require(matches.last)
        let request = try PageRequest(
            size: Int.max,
            cursor: Self.cursorText(id: newest.resultPath, value: .integer(newest.modificationMilliseconds)))

        let page = try Self.heapPage(matches, request: request).get()

        #expect(page == PageSummary(
            files: matches.dropLast().reversed().map(\.resultPath), total: matches.count, nextCursor: nil))
    }

    // MARK: The memory of a page

    /// A fake file lister that the glob engine pages through: it offers its
    /// matches to the page one at a time and counts the most matches that the
    /// page holds at one time.
    private struct CountingLister {
        /// The matches of the listing, in the walk order.
        let matches: [GlobEngine.Match]

        /// The most matches that the page held after one offer.
        private(set) var peakHeld = 0

        /// Offers each match to a page, and counts the matches that the page
        /// holds after each offer.
        ///
        /// - Parameter heap: the page that keeps the best matches.
        mutating func list(into heap: inout GlobPageHeap) {
            for match in matches {
                heap.offer(match)
                peakHeld = max(peakHeld, heap.heldCount)
            }
        }
    }

    /// The number of matches of the counting lister: many pages of
    /// ``countedPageSize``.
    private static let countedMatchCount = 1000

    /// The page size of the counting test.
    private static let countedPageSize = 7

    /// One page holds at most `first` + 1 matches at any time, whatever the
    /// number of matches of the walk.
    @Test func onePageHoldsAtMostFirstPlusOneMatches() async throws {
        var generator = SplitMix64(seed: Self.seed)
        var lister = CountingLister(
            matches: (0..<Self.countedMatchCount).map { index in
                GlobEngine.Match(
                    resultPath: "f\(index).txt",
                    modificationMilliseconds: Int64.random(in: 0...Self.latestMilliseconds, using: &generator))
            })
        let request = try PageRequest(size: Self.countedPageSize, cursor: nil)

        _ = await GlobEngine.page(pattern: Self.pattern, request: request, list: Self.list) { heap in
            lister.list(into: &heap)
        }

        #expect(lister.peakHeld == Self.countedPageSize + 1)
    }
}
