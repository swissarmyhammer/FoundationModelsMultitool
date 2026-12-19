// `FieldChangeTests` — `FieldChange`, the change of one field of an update: an
// input that gives no value keeps the field, and a given value sets it.

import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for ``FieldChange``.
@Suite("FieldChangeTests")
struct FieldChangeTests {
    @Test("an input that gives no value keeps the field")
    func noValueKeeps() {
        #expect(FieldChange<Int>(nil) == .keep)
    }

    @Test("an input that gives a value sets the field")
    func aValueSets() {
        #expect(FieldChange(3) == .set(3))
    }

    @Test("keep resolves to the current value")
    func keepResolvesToTheCurrentValue() {
        #expect(FieldChange<Int>.keep.resolved(keeping: 1) == 1)
    }

    @Test("set resolves to its value")
    func setResolvesToItsValue() {
        #expect(FieldChange.set(2).resolved(keeping: 1) == 2)
    }

    @Test("map transforms the value of set")
    func mapTransformsSet() {
        #expect(FieldChange.set(2).map { $0 * 10 } == .set(20))
    }

    @Test("map of keep keeps")
    func mapOfKeepKeeps() {
        #expect(FieldChange<Int>.keep.map { $0 * 10 } == .keep)
    }
}
