// `PatternSet` — the test "is one of these texts inside this text" for many
// texts at one time, in time linear in the length of the texts.
//
// The automaton of A. V. Aho and M. J. Corasick, "Efficient String Matching:
// An Aid to Bibliographic Search", Communications of the ACM 18(6), 1975. It is
// built one time from the patterns, and then reads each text one time, byte by
// byte. The patterns and the texts are UTF-8 bytes: UTF-8 is self-synchronizing,
// thus a match of the bytes of a valid text starts and ends at the bounds of
// Unicode scalars.
//
// `ToolReturnLedger` asks this in its two directions. A comparison of each
// value with each other value costs the product of the two counts, and that
// cost was the reason for a count with no source.

/// A set of texts, and the test whether one of them is inside a text.
struct PatternSet {
    /// One state of the automaton.
    private struct State {
        /// The next state for each byte that a pattern continues with.
        var next: [UInt8: Int] = [:]

        /// The state of the longest proper suffix of this state that is also a
        /// prefix of a pattern.
        var failure = 0

        /// Whether a pattern ends at this state, or at a state that a chain of
        /// failures reaches from it.
        var matches = false
    }

    /// The index of the start state: the empty prefix.
    private static let root = 0

    /// The states. The first one is the start state.
    private var states = [State()]

    /// Builds the automaton of `patterns`. An empty pattern is inside each
    /// text.
    ///
    /// - Parameter patterns: The texts to find.
    init(_ patterns: some Sequence<String>) {
        for pattern in patterns {
            insert(Array(pattern.utf8))
        }
        linkFailures()
    }

    /// The patterns that can be inside one of `texts`: each pattern whose
    /// UTF-8 length is at most the length of the longest text. A longer
    /// pattern cannot be inside a text, thus it needs no state.
    ///
    /// - Parameters:
    ///   - patterns: The texts to find.
    ///   - texts: The texts to read.
    /// - Returns: The patterns that fit, or none when there is no text.
    static func patterns(_ patterns: some Sequence<String>, thatFitIn texts: some Sequence<String>) -> [String] {
        guard let longest = texts.map(\.utf8.count).max() else { return [] }
        return patterns.filter { $0.utf8.count <= longest }
    }

    /// Whether one of the patterns is inside `text`.
    ///
    /// - Parameter text: The text to read.
    /// - Returns: `true` at the first pattern that the text holds.
    func isAnyPattern(in text: String) -> Bool {
        var state = Self.root
        if states[state].matches { return true }
        for byte in text.utf8 {
            state = step(from: state, with: byte)
            if states[state].matches { return true }
        }
        return false
    }

    /// Adds one pattern to the trie of the automaton.
    ///
    /// - Parameter bytes: The UTF-8 bytes of the pattern.
    private mutating func insert(_ bytes: [UInt8]) {
        var state = Self.root
        for byte in bytes {
            if let known = states[state].next[byte] {
                state = known
            } else {
                states.append(State())
                states[state].next[byte] = states.count - 1
                state = states.count - 1
            }
        }
        states[state].matches = true
    }

    /// Sets the failure of each state, in the order of the depth of the
    /// states, and carries each match along the failures.
    private mutating func linkFailures() {
        var queue = Array(states[Self.root].next.values)
        var head = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            for (byte, child) in states[state].next {
                var fallback = states[state].failure
                while fallback != Self.root, states[fallback].next[byte] == nil {
                    fallback = states[fallback].failure
                }
                let failure = states[fallback].next[byte].flatMap { $0 == child ? nil : $0 } ?? Self.root
                states[child].failure = failure
                states[child].matches = states[child].matches || states[failure].matches
                queue.append(child)
            }
        }
    }

    /// The state after `byte` from `state`.
    ///
    /// - Parameters:
    ///   - state: The state before the byte.
    ///   - byte: The byte of the text.
    /// - Returns: The state after the byte.
    private func step(from state: Int, with byte: UInt8) -> Int {
        var current = state
        while true {
            if let next = states[current].next[byte] {
                return next
            }
            if current == Self.root {
                return Self.root
            }
            current = states[current].failure
        }
    }
}
