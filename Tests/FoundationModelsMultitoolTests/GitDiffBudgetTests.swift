import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// The contents of a diff that fit in the budget of a direct call, and the number
/// of counts that the search needs (task `^f06gyk4`).
@Suite("The budget of git.diff")
struct GitDiffBudgetTests {
    /// Makes a diff with one modified function for each pair of contents.
    ///
    /// - Parameter contents: The old and the new content of each change.
    /// - Returns: The diff.
    private static func diff(_ contents: [(old: String?, new: String?)]) -> GitDiffResult {
        GitDiffResult(
            summary: DiffSummary(
                files: 1, added: 0, modified: contents.count, deleted: 0, moved: 0, renamed: 0),
            changes: contents.enumerated().map { index, content in
                DiffChange(
                    changeType: "modified", entityType: "function", entityName: "f\(index)", filePath: "a.rs",
                    oldFilePath: nil, isStructuralChange: true, entityId: "a.rs::f\(index)",
                    beforeContent: content.old, afterContent: content.new, isContentCapped: false)
            },
            correction: nil)
    }

    /// Each form of a diff where each content is whole or only its mark.
    ///
    /// - Parameter diff: The diff.
    /// - Returns: The JSON text of each form.
    private static func forms(of diff: GitDiffResult) async throws -> [String] {
        let noRoom = ModelTextBudget.units(0)
        var forms = [diff]
        for index in diff.changes.indices {
            for (path, side) in [(\DiffChange.beforeContent, "leftText"), (\DiffChange.afterContent, "rightText")] {
                guard let text = diff.changes[index][keyPath: path] else { continue }
                let mark = try await ModelText.fitted(text, in: noRoom) { _ in
                    "The rest is in the \(side) of this call."
                }
                forms += forms.map { form in
                    var form = form
                    form.changes[index][keyPath: path] = mark.text
                    // The same rule as `Diff.showing(_:in:)`: the flag tells
                    // that one or more texts of the change are cut.
                    form.changes[index].isContentCapped = form.changes[index].isContentCapped || mark.isCut
                    return form
                }
            }
        }
        return forms.map(\.generatedContent.jsonString)
    }

    /// The sizes of a content around the size of its mark, where the smallest form
    /// is not clear.
    private static let sizes = 72...88

    /// Contents with quotes and line ends, which have escapes in JSON, and with
    /// characters that have more than one unit or byte.
    ///
    /// - Parameter size: The size of the first content.
    /// - Returns: The diff of four changes.
    private static func diff(around size: Int) -> GitDiffResult {
        func text(_ offset: Int, _ end: String) -> String { String(repeating: "x", count: size + offset) + end }
        return diff([
            (text(0, ""), text(1, "\"")), (text(-1, "}\n"), text(2, " {\n}")), (nil, text(3, "y")),
            (text(-9, "\u{E9}\u{E9}\u{E9}"), text(-9, "e\u{301}\u{1F600}\u{1F600}")),
        ])
    }

    @Test(
        "no diff is too large when a form fits", arguments: sizes, GroupingCounter.all)
    func aFormThatFitsIsFound(_ size: Int, _ counter: GroupingCounter) async throws {
        let diff = Self.diff(around: size)
        let smallest = try #require(try await Self.forms(of: diff).map(counter.count).min())
        let whole = counter.count(diff.generatedContent.jsonString)

        for room in (smallest - 2)...max(smallest, whole) {
            let result = try await Diff.fitting(diff, of: .inline, in: counter.budget(room))
            let tokens = counter.count(result.generatedContent.jsonString)

            #expect(tokens <= max(room, smallest), "room \(room), smallest \(smallest)")
        }
    }

    /// A diff with one change has two texts, thus its choice is exact: the old
    /// text is whole when a form with the whole old text fits.
    @Test("the old text of one change has the priority", arguments: sizes, GroupingCounter.all)
    func theOldTextHasThePriority(_ size: Int, _ counter: GroupingCounter) async throws {
        let old = String(repeating: "o", count: size)
        let diff = Self.diff([(old, String(repeating: "n", count: size))])
        let forms = try await Self.forms(of: diff)
        let withOld = try #require(forms.filter { $0.contains(old) }.map(counter.count).min())

        for room in withOld...(withOld + size) {
            let result = try await Diff.fitting(diff, of: .inline, in: counter.budget(room))

            #expect(result.changes[0].beforeContent == old, "room \(room)")
        }
    }

    /// What the counter of a host counted.
    private struct Counts {
        /// The counts of the complete result.
        var complete = 0

        /// The counts of one change.
        var rows = 0
    }

    /// Fits a diff with a counter that records its calls.
    private static func counts(of diff: GitDiffResult, in room: Int) async throws -> Counts {
        let counts = Mutex(Counts())
        let budget = ModelTextBudget(tokensLeft: { room }) { text in
            let isComplete = text.contains("\"summary\"")
            counts.withLock { counts in
                if isComplete { counts.complete += 1 } else { counts.rows += 1 }
            }
            return text.utf8.count
        }
        _ = try await Diff.fitting(diff, of: .inline, in: budget)
        return counts.withLock { $0 }
    }

    /// The number of steps of a binary search.
    private static func steps(of count: Int) -> Int {
        Int.bitWidth - count.leadingZeroBitCount
    }

    /// The limits are the sums that `ModelTextRoom.fitting(rows:completing:)`
    /// tells.
    @Test("1000 changes need a fixed number of counts of the complete result")
    func theNumberOfCompleteCountsIsFixed() async throws {
        let combinations = 4
        let smallestResults = 5
        let text = String(repeating: "let value = 1;\n", count: 8)
        let diff = Self.diff(Array(repeating: (text, text + "let last = 2;\n"), count: 1000))
        let whole = diff.generatedContent.jsonString.utf8.count

        // The first count finds that the whole result does not fit.
        let small = try await Self.counts(of: diff, in: 0)
        #expect(small.complete == 1 + smallestResults)
        #expect(small.rows == combinations * diff.changes.count)

        let large = try await Self.counts(of: diff, in: whole - 1)
        let cuts = 2 * (1 + Self.steps(of: text.count + "let last = 2;\n".count))
        #expect(large.complete <= 1 + smallestResults + Self.steps(of: diff.changes.count) + combinations + cuts)
        #expect(large.rows == combinations * diff.changes.count)
    }
}
