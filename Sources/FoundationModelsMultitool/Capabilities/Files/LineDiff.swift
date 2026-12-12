// `LineDiff` — the one line-level diff in the package: a
// longest-common-subsequence alignment of two line arrays.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// LineDiff.swift`. The type is internal, the same way `PathGuard` and
// `FileLines` beside it are.
//
// eventplan.md § "Consolidation of the siblings": two very different
// consumers need the same alignment, thus it lives here once. `GitPatch`
// renders a change set as unified-diff hunks. The edit engine, which ports
// on a later file-verb card, renders a near-miss as a find-versus-current
// line diff. Both ask the same question — which lines are common, which
// were removed, which were added — thus both get the same answer from the
// same code.
//
// The alignment is the classic dynamic-programming LCS walk, preceded by
// common-prefix trimming (and, when the caller opts in, common-suffix
// trimming). Trimming is what makes a whole-file diff affordable: a typical
// edit shares almost every line with the original, thus the table covers
// only the region that differs. A differing region too large to align (see
// `maximumTableCells`) degrades to "everything removed, everything added",
// which is a correct — if coarse — diff rather than a pathological
// allocation. A caller takes `alignment`, which tells it so, and tells its
// reader with `wholeReplacementNote`: the coarse diff is never silent.

import Foundation

/// A longest-common-subsequence alignment of two line arrays.
///
/// See the file header for the port provenance and the two consumers that
/// share this alignment.
enum LineDiff {
    /// One aligned line: which side of the comparison it came from.
    ///
    /// Generic over the element, thus a caller can diff bare line texts or
    /// lines paired with their terminators, whichever equality it needs.
    enum Change<Element: Equatable>: Equatable {
        /// The line is present, identical, in both inputs.
        case unchanged(Element)

        /// The line is present in the first input but absent from the second.
        case removed(Element)

        /// The line is present in the second input but absent from the first.
        case added(Element)
    }

    /// The largest dynamic-programming table the alignment will build, in cells.
    ///
    /// The reason is the size of the table of this diff.
    /// ``longestCommonSubsequenceTable(_:_:)`` makes one `Int` cell for each
    /// pair of differing lines, thus the table grows with the *product* of
    /// the two differing regions: quadratic in the file size. One `Int` is
    /// 8 bytes on a 64-bit Mac, thus this bound keeps one table at about
    /// 8 MB and its fill at one million compares of two lines. A region pair
    /// past this bound is a wholesale rewrite whose line-by-line alignment
    /// would be unreadable anyway, thus it degrades to a whole-region
    /// replacement instead of that allocation.
    private static let maximumTableCells = 1_000_000

    /// The note of a diff that shows a region as a whole replacement.
    ///
    /// A region past ``maximumTableCells`` is "everything removed, everything
    /// added". That diff is correct, but it does not show which lines stayed,
    /// so the result says so: a cut is never silent (card ^442p8ys).
    static let wholeReplacementNote =
        "Note: a region is too large to align line by line, so the diff shows it as a whole replacement."

    /// One alignment of two line arrays: the changes, and whether the
    /// differing region is a whole replacement.
    struct Alignment<Element: Equatable>: Equatable {
        /// The aligned changes, in order.
        let changes: [Change<Element>]

        /// `true` when the differing region is past ``maximumTableCells``, so
        /// ``changes`` show it as "everything removed, everything added". The
        /// caller then tells its reader with ``wholeReplacementNote``.
        let isWholeReplacement: Bool
    }

    /// Align `old` against `new`, and report each line as unchanged, removed, or added.
    ///
    /// Common-prefix trimming is invisible: the walk consumes equal leading
    /// elements as unchanged anyway, thus trimming them only shrinks the
    /// table. Common-suffix trimming is **not** invisible — it anchors
    /// trailing matches where the untrimmed walk anchors the earliest match,
    /// thus two inputs that share repeated lines get a different (equally
    /// long, equally valid) alignment. It is therefore opt-in: ``GitPatch``
    /// takes it, because the anchored trailing match keeps a late edit in a
    /// long file from a re-alignment of the whole tail; the edit engine's
    /// near-miss diff does not take it, thus for any differing region within
    /// ``maximumTableCells`` its reported alignment stays exactly what it has
    /// always been. Past that bound the alignment degrades to a whole-region
    /// replacement rather than an allocation quadratic in the file.
    ///
    /// - Parameters:
    ///   - old: the first (left) line array.
    ///   - new: the second (right) line array.
    ///   - trimmingCommonSuffix: whether to anchor the shared trailing lines
    ///     before the alignment; defaults to `false`.
    /// - Returns: the aligned changes, in order; unchanged lines carry the
    ///   element from `old` (equal to the one in `new`).
    static func changes<Element: Equatable>(
        from old: [Element],
        to new: [Element],
        trimmingCommonSuffix: Bool = false
    ) -> [Change<Element>] {
        alignment(from: old, to: new, trimmingCommonSuffix: trimmingCommonSuffix).changes
    }

    /// Align `old` against `new` as ``changes(from:to:trimmingCommonSuffix:)``
    /// does, and also tell if the differing region is a whole replacement.
    ///
    /// A caller that shows the diff to a reader takes this form, so the
    /// changes and the flag come from one alignment and cannot disagree.
    ///
    /// - Parameters:
    ///   - old: the first (left) line array.
    ///   - new: the second (right) line array.
    ///   - trimmingCommonSuffix: whether to anchor the shared trailing lines
    ///     before the alignment; defaults to `false`.
    /// - Returns: the alignment.
    static func alignment<Element: Equatable>(
        from old: [Element],
        to new: [Element],
        trimmingCommonSuffix: Bool = false
    ) -> Alignment<Element> {
        let regions = differingRegions(old, new, trimmingCommonSuffix: trimmingCommonSuffix)
        let fits = fitsTheTable(regions.old.count, regions.new.count)
        let middle =
            fits
            ? alignedMiddle(Array(regions.old), Array(regions.new))
            : regions.old.map { Change.removed($0) } + regions.new.map { Change.added($0) }
        return Alignment(
            changes: old[..<regions.prefix].map { Change.unchanged($0) } + middle
                + old[(old.count - regions.suffix)...].map { Change.unchanged($0) },
            isWholeReplacement: !fits)
    }

    /// The regions of `old` and `new` between their common prefix and, when
    /// the caller opts in, their common suffix.
    ///
    /// - Parameters:
    ///   - old: the first line array.
    ///   - new: the second line array.
    ///   - trimmingCommonSuffix: whether to take the shared trailing lines away.
    /// - Returns: the length of the common prefix and of the common suffix,
    ///   and the differing region of each side.
    private static func differingRegions<Element: Equatable>(
        _ old: [Element], _ new: [Element], trimmingCommonSuffix: Bool
    ) -> (prefix: Int, suffix: Int, old: ArraySlice<Element>, new: ArraySlice<Element>) {
        let prefix = commonPrefixLength(old, new)
        let suffix = trimmingCommonSuffix ? commonSuffixLength(old, new, beyond: prefix) : 0
        return (prefix, suffix, old[prefix..<(old.count - suffix)], new[prefix..<(new.count - suffix)])
    }

    /// Tells if the table of two regions stays in ``maximumTableCells``.
    ///
    /// - Parameters:
    ///   - oldCount: the line count of the first region.
    ///   - newCount: the line count of the second region.
    /// - Returns: `true` when the alignment builds the table.
    private static func fitsTheTable(_ oldCount: Int, _ newCount: Int) -> Bool {
        oldCount * newCount <= maximumTableCells
    }

    /// The number of leading elements `old` and `new` share.
    ///
    /// - Parameters:
    ///   - old: the first line array.
    ///   - new: the second line array.
    /// - Returns: the shared leading length.
    private static func commonPrefixLength<Element: Equatable>(_ old: [Element], _ new: [Element])
        -> Int
    {
        var length = 0
        while length < old.count, length < new.count, old[length] == new[length] {
            length += 1
        }
        return length
    }

    /// The number of trailing elements `old` and `new` share, without reach back into the common prefix.
    ///
    /// - Parameters:
    ///   - old: the first line array.
    ///   - new: the second line array.
    ///   - prefix: the already-matched common prefix length the suffix must not overlap.
    /// - Returns: the shared trailing length.
    private static func commonSuffixLength<Element: Equatable>(
        _ old: [Element],
        _ new: [Element],
        beyond prefix: Int
    ) -> Int {
        let limit = min(old.count, new.count) - prefix
        var length = 0
        while length < limit, old[old.count - 1 - length] == new[new.count - 1 - length] {
            length += 1
        }
        return length
    }

    /// Align the differing middle regions, which fit the table bound.
    ///
    /// - Parameters:
    ///   - old: the first region's lines.
    ///   - new: the second region's lines.
    /// - Returns: the aligned changes for the region.
    private static func alignedMiddle<Element: Equatable>(_ old: [Element], _ new: [Element])
        -> [Change<Element>]
    {
        let table = longestCommonSubsequenceTable(old, new)
        var result: [Change<Element>] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < old.count, newIndex < new.count {
            if old[oldIndex] == new[newIndex] {
                result.append(.unchanged(old[oldIndex]))
                oldIndex += 1
                newIndex += 1
            } else if table[oldIndex + 1][newIndex] >= table[oldIndex][newIndex + 1] {
                result.append(.removed(old[oldIndex]))
                oldIndex += 1
            } else {
                result.append(.added(new[newIndex]))
                newIndex += 1
            }
        }
        result += old[oldIndex...].map { Change.removed($0) }
        result += new[newIndex...].map { Change.added($0) }
        return result
    }

    /// The longest-common-subsequence length table for two line arrays.
    ///
    /// `table[i][j]` is the LCS length of `left[i...]` and `right[j...]`, thus
    /// the alignment can be reconstructed forward from the origin.
    ///
    /// - Parameters:
    ///   - left: the first line array.
    ///   - right: the second line array.
    /// - Returns: a `(left.count + 1)` by `(right.count + 1)` length table.
    private static func longestCommonSubsequenceTable<Element: Equatable>(
        _ left: [Element],
        _ right: [Element]
    ) -> [[Int]] {
        var table = Array(repeating: Array(repeating: 0, count: right.count + 1), count: left.count + 1)
        for i in stride(from: left.count - 1, through: 0, by: -1) {
            for j in stride(from: right.count - 1, through: 0, by: -1) {
                table[i][j] =
                    left[i] == right[j]
                    ? table[i + 1][j + 1] + 1
                    : max(table[i + 1][j], table[i][j + 1])
            }
        }
        return table
    }
}
