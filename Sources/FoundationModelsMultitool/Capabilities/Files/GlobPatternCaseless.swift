// `GlobPattern` caseless match — the rule of a macOS volume with no letter
// case, for the host exclude patterns (^b14eb4h).
//
// The rule: a path is excluded when ONE of its spellings matches the pattern.
// A spelling is each text with the same canonical caseless form (see
// `CanonicalCaseless`). When a word such as "one character" has more than one
// meaning, the match takes the union of the meanings, thus an unknown case
// makes the match more strict and never less strict. A host pattern is never
// less strict than the comparison of main: the match of main is one of the
// meanings.
//
// - The name is changed to its caseless form one time for each path, and each
//   pattern uses the same form. A literal of the pattern is changed to its
//   caseless form when the pattern compiles, and it matches the same scalars.
// - `*` consumes any count of scalars of the form. It can stop between a base
//   and its mark, and inside the form of one letter (`stras*` matches straße).
// - `?` consumes one unit: one scalar of the form, or the cluster of the form
//   that starts there, or the caseless form of one scalar (for example `ss`),
//   or the form of the raw character of the name that starts there.
// - A class consumes the same units. A unit is in the class when a candidate
//   scalar of the unit is a member, or has a value between the RAW scalars of
//   the two range ends, or when the form of a member is the unit. The
//   candidates are the raw scalar of the name (when the unit is the form of
//   one raw scalar), each scalar with the same form, and for a unit of one
//   scalar the scalar and its lower, upper and title case of one scalar.
// - A positive class also matches a raw character that the comparison of
//   main finds in the class. A negated class matches a unit when the
//   comparison of main matches it, or when no candidate of the unit is in the
//   class (the decision of the coordinator).

extension GlobPattern {

    // MARK: The path

    /// One path component in its caseless form, with the units that `?` and
    /// a class can consume.
    struct CaselessName {
        /// The scalars of the canonical caseless form of the name.
        let scalars: [Unicode.Scalar]

        /// For each position of ``scalars`` and the end, the end of the
        /// extended grapheme cluster of the form that starts there, or `nil`.
        let clusterEnds: [Int?]

        /// For each position of ``scalars`` and the end, the raw character of
        /// the name whose form starts there and the end of that form, or `nil`.
        let rawCharacters: [(end: Int, character: Character)?]

        /// Changes one name to its caseless form.
        ///
        /// - Parameter name: the raw name of one path component.
        init(_ name: Substring) {
            var scalars: [Unicode.Scalar] = []
            var rawCharacters: [(end: Int, character: Character)?] = []
            for character in name {
                let form = CanonicalCaseless.form(of: String(character))
                rawCharacters.append((scalars.count + form.count, character))
                rawCharacters.append(contentsOf: repeatElement(nil, count: max(form.count - 1, 0)))
                scalars += form
            }
            rawCharacters.append(nil)
            var clusterEnds = [Int?](repeating: nil, count: scalars.count + 1)
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars)
            var position = 0
            for cluster in String(view) {
                let end = position + cluster.unicodeScalars.count
                clusterEnds[position] = end
                position = end
            }
            self.scalars = scalars
            self.clusterEnds = clusterEnds
            self.rawCharacters = rawCharacters
        }

        /// The end of each unit that `?` or a class can consume at a
        /// position, one time each, in increasing order.
        ///
        /// - Parameter start: the position of the unit in ``scalars``.
        /// - Returns: the ends; no end at the end of the name.
        func unitEnds(at start: Int) -> [Int] {
            guard start < scalars.count else { return [] }
            var ends: Set<Int> = [start + 1]
            if let end = clusterEnds[start] { ends.insert(end) }
            if let raw = rawCharacters[start] { ends.insert(raw.end) }
            let tables = CanonicalCaseless.tables
            for length in tables.longFormLengths where start + length <= scalars.count {
                if tables.longForms.contains(CanonicalCaseless.key(scalars[start..<(start + length)])) {
                    ends.insert(start + length)
                }
            }
            return ends.sorted()
        }

        /// The raw character of the name when a unit is exactly its form.
        ///
        /// - Parameters:
        ///   - start: the start of the unit.
        ///   - end: the end of the unit.
        /// - Returns: the raw character, or `nil`.
        func rawCharacter(from start: Int, to end: Int) -> Character? {
            guard let raw = rawCharacters[start], raw.end == end else { return nil }
            return raw.character
        }
    }

    /// A relative path in its caseless form. Each name is changed one time,
    /// and each pattern and each parent folder uses the same form.
    struct CaselessPath {
        /// The raw path, with `/` between its components, for the comparison
        /// of main.
        let text: String

        /// The caseless form of each name.
        let names: ArraySlice<CaselessName>

        /// The raw names, for the text of a parent folder.
        private let rawNames: ArraySlice<Substring>

        /// Whether the path has no name.
        var isEmpty: Bool { names.isEmpty }

        /// The path of each folder that holds the item, the outer folder first.
        var parents: [CaselessPath] {
            names.indices.dropFirst().map { CaselessPath(rawNames: rawNames[..<$0], names: names[..<$0]) }
        }

        /// Changes a relative path to its caseless form.
        ///
        /// - Parameter relativePath: the path, with `/` between its components.
        init(_ relativePath: String) {
            let parts = relativePath.unicodeScalars.split(separator: "/").map(Substring.init)
            text = relativePath
            rawNames = parts[...]
            names = parts.map(CaselessName.init)[...]
        }

        /// Makes the path of a parent folder.
        private init(rawNames: ArraySlice<Substring>, names: ArraySlice<CaselessName>) {
            text = rawNames.joined(separator: "/")
            self.rawNames = rawNames
            self.names = names
        }
    }

    // MARK: The tokens

    /// One token of a component for the caseless match.
    enum CaselessToken: Sendable {
        /// The `*` wildcard, matching any count of scalars of the form.
        case anyRun

        /// The `?` wildcard, matching one unit.
        case anyUnit

        /// One scalar of the caseless form of a literal.
        case scalar(Unicode.Scalar)

        /// A `[...]` class, matching one unit.
        case unitClass(CaselessClass)
    }

    /// A `[...]` class of the caseless match.
    struct CaselessClass: Sendable {
        /// Whether the class is negated (`[!...]` or `[^...]`).
        let negated: Bool

        /// The raw member scalars.
        let members: Set<Unicode.Scalar>

        /// The caseless form of each member.
        let memberForms: Set<[UInt32]>

        /// The values of the raw scalars of the two ends of each range.
        let ranges: [(low: UInt32, high: UInt32)]

        /// The same class, not negated, for the comparison of main.
        let reference: CharacterClass

        /// Whether each member and each range end is ASCII. A scalar that is
        /// not ASCII is then never a member, thus the class reads no table.
        let isASCII: Bool

        /// Makes a class from its parsed parts.
        ///
        /// - Parameters:
        ///   - negated: whether the class is negated.
        ///   - members: the raw member scalars.
        ///   - ranges: the raw range ends.
        init(negated: Bool, members: [Unicode.Scalar], ranges: [(Unicode.Scalar, Unicode.Scalar)]) {
            self.negated = negated
            self.members = Set(members)
            memberForms = Set(members.map { CanonicalCaseless.key(CanonicalCaseless.form(of: String($0))) })
            self.ranges = ranges.map { ($0.0.value, $0.1.value) }
            reference = CharacterClass(
                negated: false, characters: members.map(Character.init),
                ranges: ranges.map { (Character($0.0), Character($0.1)) })
            isASCII = members.allSatisfy(\.isASCII) && ranges.allSatisfy { $0.0.isASCII && $0.1.isASCII }
        }

        /// Whether the class matches one unit of a name.
        ///
        /// - Parameters:
        ///   - name: the name in its caseless form.
        ///   - start: the start of the unit.
        ///   - end: the end of the unit.
        /// - Returns: `true` when the class matches the unit (with its negation).
        func matches(_ name: CaselessName, from start: Int, to end: Int) -> Bool {
            let raw = name.rawCharacter(from: start, to: end)
            let hit = holds(name.scalars[start..<end], raw: raw)
            let mainHit = raw.map { reference.contains($0, caseSensitive: false) } ?? false
            return negated ? !hit || (raw != nil && !mainHit) : hit || mainHit
        }

        /// Whether a candidate of a unit is in the class, with no negation.
        ///
        /// - Parameters:
        ///   - unit: the scalars of the unit, in the caseless form.
        ///   - raw: the raw character when the unit is exactly its form.
        /// - Returns: `true` when the form of a member is the unit, or when a
        ///   candidate scalar is a member or in a range.
        private func holds(_ unit: ArraySlice<Unicode.Scalar>, raw: Character?) -> Bool {
            let key = CanonicalCaseless.key(unit)
            if memberForms.contains(key) { return true }
            var candidates: [Unicode.Scalar] = []
            if let raw, raw.unicodeScalars.count == 1, let scalar = raw.unicodeScalars.first {
                candidates.append(scalar)
            }
            if unit.count == 1, let scalar = unit.first {
                candidates.append(scalar)
                let properties = scalar.properties
                for mapping in [properties.lowercaseMapping, properties.uppercaseMapping, properties.titlecaseMapping]
                where mapping.unicodeScalars.count == 1 {
                    candidates.append(contentsOf: mapping.unicodeScalars)
                }
            }
            if !isASCII {
                candidates.append(contentsOf: CanonicalCaseless.tables.spellings[key] ?? [])
            }
            return candidates.contains { candidate in
                members.contains(candidate)
                    || ranges.contains { candidate.value >= $0.low && candidate.value <= $0.high }
            }
        }
    }

    // MARK: The match

    /// Whether a path in its caseless form matches this pattern.
    ///
    /// The path matches when the comparison of main matches its raw text, or
    /// when the caseless match matches it. Thus the match is never less strict
    /// than main.
    ///
    /// - Parameter path: the candidate path relative to the search root.
    /// - Returns: `true` when the path matches.
    func matches(_ path: CaselessPath) -> Bool {
        var steps = 0
        return matches(relativePath: path.text, caseSensitive: false) || caselessMatches(path, steps: &steps)
    }

    /// Whether the caseless match alone matches a path, and the number of its
    /// steps.
    ///
    /// The test seam of ``matches(_:)``. A step is one state of a segment
    /// match (a token position and a scalar position), or one `**` state that
    /// a path component carries. The steps are not more than the caseless
    /// token count plus one, times the scalar count of the caseless form plus
    /// one, for each pair of a pattern component and a path component.
    ///
    /// - Parameters:
    ///   - path: the candidate path relative to the search root.
    ///   - steps: the counter that each step of the match increments.
    /// - Returns: `true` when the caseless match matches.
    func caselessMatches(_ path: CaselessPath, steps: inout Int) -> Bool {
        guard let caselessComponents else { return false }
        if isFilenameOnly {
            guard case .segment(let tokens) = caselessComponents[0], let name = path.names.last else { return false }
            return Self.caselessSegmentMatches(tokens, name, steps: &steps)
        }
        return Self.componentsMatch(caselessComponents, path.names, steps: &steps) { tokens, name, steps in
            Self.caselessSegmentMatches(tokens, name, steps: &steps)
        }
    }

    /// Whether the caseless tokens of one component match a name.
    ///
    /// The match keeps the set of reached states. A state is a token position
    /// and a scalar position. The match visits each state one time at most,
    /// in the order of the scalar positions, thus it does not backtrack. A
    /// state tries at most one end for a literal, two for a `*`, and the unit
    /// ends of ``CaselessName/unitEnds(at:)`` for a `?` or a class: one, the
    /// cluster, the raw character, and one for each length of the long forms.
    ///
    /// - Parameters:
    ///   - tokens: the caseless tokens of one pattern component.
    ///   - name: the name in its caseless form.
    ///   - steps: the counter that each visited state increments.
    /// - Returns: `true` when the tokens match the whole name.
    static func caselessSegmentMatches(_ tokens: [CaselessToken], _ name: CaselessName, steps: inout Int) -> Bool {
        let width = name.scalars.count + 1
        var reached = [Bool](repeating: false, count: (tokens.count + 1) * width)
        reached[0] = true
        for position in 0..<width {
            for tokenIndex in 0...tokens.count where reached[tokenIndex * width + position] {
                steps += 1
                guard tokenIndex < tokens.count else { continue }
                let next = (tokenIndex + 1) * width
                switch tokens[tokenIndex] {
                case .anyRun:
                    reached[next + position] = true
                    if position < name.scalars.count { reached[tokenIndex * width + position + 1] = true }
                case .scalar(let expected):
                    if position < name.scalars.count, name.scalars[position] == expected {
                        reached[next + position + 1] = true
                    }
                case .anyUnit:
                    for end in name.unitEnds(at: position) { reached[next + end] = true }
                case .unitClass(let unitClass):
                    for end in name.unitEnds(at: position) where unitClass.matches(name, from: position, to: end) {
                        reached[next + end] = true
                    }
                }
            }
        }
        return reached[tokens.count * width + name.scalars.count]
    }

    // MARK: Compilation

    /// Compiles a raw glob pattern into caseless components.
    ///
    /// - Parameter pattern: the raw glob pattern.
    /// - Returns: one component for each part between two `/` scalars.
    /// - Throws: ``GlobPatternError`` when a `[` class is unterminated.
    static func compileCaseless(_ pattern: String) throws -> [Component<[CaselessToken]>] {
        let parts = pattern.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false)
        let components: [Component<[CaselessToken]>] = try parts.map(Substring.init).map { part in
            String(part) == recursiveComponent ? .recursive : .segment(try compileCaselessSegment(part))
        }
        return components.isEmpty ? [.segment([])] : components
    }

    /// Compiles one path component into caseless tokens.
    ///
    /// The syntax is read for each scalar, thus a `*` followed by a mark is a
    /// wildcard. Each run of literal scalars gives the scalars of its caseless
    /// form. Consecutive `*` give one ``CaselessToken/anyRun``.
    ///
    /// - Parameter part: the raw component text.
    /// - Returns: the compiled tokens.
    /// - Throws: ``GlobPatternError`` when a `[` class is unterminated.
    static func compileCaselessSegment(_ part: Substring) throws -> [CaselessToken] {
        let scalars = Array(part.unicodeScalars)
        var tokens: [CaselessToken] = []
        var literal = String.UnicodeScalarView()
        func endLiteral() {
            tokens.append(contentsOf: CanonicalCaseless.form(of: String(literal)).map(CaselessToken.scalar))
            literal = String.UnicodeScalarView()
        }
        var index = 0
        while index < scalars.count {
            switch scalars[index] {
            case "*":
                endLiteral()
                if case .anyRun = tokens.last {} else { tokens.append(.anyRun) }
                index += 1
            case "?":
                endLiteral()
                tokens.append(.anyUnit)
                index += 1
            case "[":
                endLiteral()
                let parts = try parseClassParts(scalars, from: index)
                tokens.append(.unitClass(CaselessClass(negated: parts.negated, members: parts.members, ranges: parts.ranges)))
                index = parts.next
            default:
                literal.append(scalars[index])
                index += 1
            }
        }
        endLiteral()
        return tokens
    }
}
