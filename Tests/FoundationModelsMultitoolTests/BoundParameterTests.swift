@testable import FoundationModelsMultitool
import Testing

/// Tests for ``BoundParameter``: the shared bound check and corrective message
/// of a bounded integer verb parameter.
@Suite("BoundParameter")
struct BoundParameterTests {
    /// The smallest value of the bound under test.
    private static let minimum = 1

    /// The largest value of the bound under test.
    private static let maximum = 20

    /// The bound with a minimum and a maximum.
    private static let bound = BoundParameter(
        parameterName: "count", typeDescription: "result count", minimum: minimum, maximum: maximum)

    /// The bound with only a minimum.
    private static let openBound = BoundParameter(
        parameterName: "limit", typeDescription: "line count", minimum: minimum)

    /// The corrective message that names the two ends of ``bound``.
    private static let correction = "The `count` parameter must be a result count between 1 and 20."

    /// A bound with a maximum names the two ends in its corrective message.
    @Test func boundWithAMaximumNamesBothEnds() {
        #expect(Self.bound.correctiveMessage == Self.correction)
    }

    /// A bound with a maximum accepts each end and refuses each value that is
    /// one step outside it.
    @Test func boundWithAMaximumChecksBothEnds() {
        #expect(Self.bound.violation(Self.minimum) == nil)
        #expect(Self.bound.violation(Self.maximum) == nil)
        #expect(Self.bound.violation(Self.minimum - 1) == Self.correction)
        #expect(Self.bound.violation(Self.maximum + 1) == Self.correction)
    }

    /// A bound with only a minimum names the minimum in its corrective message.
    @Test func boundWithOnlyAMinimumNamesTheMinimum() {
        #expect(Self.openBound.correctiveMessage == "The `limit` parameter must be a line count of 1 or more.")
    }

    /// A bound with only a minimum accepts a large value.
    @Test func boundWithOnlyAMinimumAcceptsALargeValue() {
        #expect(Self.openBound.violation(Int.max) == nil)
    }
}
