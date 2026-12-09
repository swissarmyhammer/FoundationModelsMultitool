// `CanonicalCaseless` — the caseless form of a name that a macOS volume with
// no letter case uses, and the two tables that the host exclude patterns read.
//
// The form is the canonical caseless form of the Unicode standard (definition
// D145): the canonical decomposition, then the full case folding, then the
// canonical decomposition again. Two names with the same form are one name for
// the volume. Each such name is a "spelling" of the other.
//
// The source of the Unicode data is the runtime: the `Unicode.Scalar.Properties`
// of the Swift standard library (the case mappings and `changesWhenCaseFolded`)
// and the canonical decomposition of Foundation
// (`decomposedStringWithCanonicalMapping`). Thus the Unicode version is the
// version of the runtime. The standard library has no full case folding, so the
// folding of a scalar is its lower case, then the upper case of that, then the
// lower case again (from 8e604e44): more than one lower case letter can have the
// same upper case letter.

import Foundation

/// The canonical caseless form of a text, and the tables of its inverse.
enum CanonicalCaseless {

    /// The canonical caseless form of a text, as its scalars.
    ///
    /// The form of a text is the concatenation of the forms of its extended
    /// grapheme clusters. ASCII text gives its lower case.
    ///
    /// - Parameter text: the text.
    /// - Returns: the scalars of the canonical caseless form.
    static func form<Text: StringProtocol>(of text: Text) -> [Unicode.Scalar] {
        guard !text.utf8.allSatisfy(UTF8.isASCII) else { return Array(text.lowercased().unicodeScalars) }
        var folded = String.UnicodeScalarView()
        for scalar in String(text).decomposedStringWithCanonicalMapping.unicodeScalars {
            guard scalar.properties.changesWhenCaseFolded else {
                folded.append(scalar)
                continue
            }
            for upper in scalar.properties.lowercaseMapping.uppercased().unicodeScalars {
                // A capital letter that the folding keeps, for example a
                // Cherokee letter, stays a capital letter.
                folded.append(
                    contentsOf: upper.properties.changesWhenCaseFolded
                        ? upper.properties.lowercaseMapping.unicodeScalars : String(upper).unicodeScalars)
            }
        }
        return Array(String(folded).decomposedStringWithCanonicalMapping.unicodeScalars)
    }

    /// The scalar values of a sequence of scalars, the key of the tables.
    ///
    /// - Parameter scalars: the scalars.
    /// - Returns: the value of each scalar, in order.
    static func key<Scalars: Sequence<Unicode.Scalar>>(_ scalars: Scalars) -> [UInt32] {
        scalars.map(\.value)
    }

    /// The tables, made one time for each process from the Unicode data of the
    /// runtime. Only a host pattern with `?` or a class reads them.
    ///
    /// The tables are fixed constants, not a cache of results: they depend only
    /// on the Unicode version of the runtime.
    static let tables = Tables()

    /// The inverse of the caseless form, for each scalar whose form is not
    /// the scalar itself.
    struct Tables: Sendable {
        /// For each caseless form, each scalar that has that form and that is
        /// not the form itself (the inverse table "Inv" of the design).
        let spellings: [[UInt32]: [Unicode.Scalar]]

        /// Each caseless form of one scalar that has more than one scalar,
        /// for example `ss` for ß (the table "M" of the design).
        let longForms: Set<[UInt32]>

        /// The scalar count of each member of ``longForms``, one time each.
        let longFormLengths: [Int]

        /// Makes the tables from each assigned scalar of the runtime.
        init() {
            var spellings: [[UInt32]: [Unicode.Scalar]] = [:]
            var longForms: Set<[UInt32]> = []
            for value in UInt32(0)...0x10_FFFF {
                // An unassigned scalar and a private use scalar have no
                // decomposition and no case mapping.
                guard let scalar = Unicode.Scalar(value),
                    ![.unassigned, .privateUse].contains(scalar.properties.generalCategory)
                else {
                    continue
                }
                let form = CanonicalCaseless.key(CanonicalCaseless.form(of: String(scalar)))
                guard form != [value] else { continue }
                spellings[form, default: []].append(scalar)
                if form.count > 1 { longForms.insert(form) }
            }
            self.spellings = spellings
            self.longForms = longForms
            longFormLengths = Set(longForms.map(\.count)).sorted()
        }
    }
}
