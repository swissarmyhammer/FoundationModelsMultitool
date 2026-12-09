// `SplitMix64` — the seeded generator of pseudo-random numbers of the test
// suites that compare a page with a reference over many random trees.
//
// A seeded generator makes each tree, thus each run gives the same trees and
// no test reads the clock.

/// A seeded generator of pseudo-random numbers: SplitMix64, from Steele, Lea
/// and Flood, "Fast Splittable Pseudorandom Number Generators" (OOPSLA 2014).
/// The three constants are those of the paper.
struct SplitMix64: RandomNumberGenerator {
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
