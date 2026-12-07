// `GitPageCursor` — the cursor of a page of a list of the git capability: the
// commits of `tools.git.log`, and the files of `tools.git.commit`.
//
// Each list gives pages of 10 items with a cursor: the decision of the user of
// 2026-12-07 (card `01M988B2M8R3ZCWRV2Z9W21DQJ`). The cursor holds the full sha
// of the commit that the ref of the first call named, and the number of items
// before the next page. The history below a fixed sha does not change, and
// neither do the files of a fixed commit. Thus a new commit between two calls
// does not move a page, also when the ref of the first call was a branch or
// HEAD. A place number alone with the ref is not stable, because the ref can
// move.
//
// For the model, the cursor is an opaque text: the description tells it to
// give `nextCursor` as `cursor`, and not how the text is made. A text that is
// not a cursor is a correction, not an error.

import Foundation

/// The place of the next page of a list of the git capability.
struct GitPageCursor: Equatable, Sendable {

    /// The character between the sha and the number in the text.
    private static let separator: Character = ":"

    /// The numbers of hex characters that a full sha has: 40 for SHA-1 and 64
    /// for SHA-256, the two object formats of git (`git_oid_t` of libgit2:
    /// `GIT_OID_SHA1_HEXSIZE` and `GIT_OID_SHA256_HEXSIZE`).
    private static let shaLengths: Set<Int> = [40, 64]

    /// The full sha of the commit that the list reads.
    let sha: String

    /// The number of items of the list before the next page.
    let skip: Int

    /// Makes the cursor of a place.
    ///
    /// - Parameters:
    ///   - sha: The full sha of the commit that the list reads.
    ///   - skip: The number of items before the next page.
    init(sha: String, skip: Int) {
        self.sha = sha
        self.skip = skip
    }

    /// Reads the text of a cursor that a call gives.
    ///
    /// - Parameter text: The text of the `cursor` argument.
    /// - Returns: The cursor, or `nil` when the text is not a cursor.
    init?(_ text: String) {
        guard let separatorIndex = text.lastIndex(of: Self.separator),
            let skip = Int(text[text.index(after: separatorIndex)...]), skip >= 0
        else { return nil }
        let sha = String(text[..<separatorIndex])
        guard Self.shaLengths.contains(sha.count), sha.allSatisfy(\.isHexDigit) else { return nil }
        self.init(sha: sha.lowercased(), skip: skip)
    }

    /// The text of the cursor, which a result gives as `nextCursor`.
    var text: String {
        "\(sha)\(Self.separator)\(skip)"
    }

    /// The correction for a `cursor` argument that is not a cursor.
    ///
    /// - Parameter text: The text of the argument.
    /// - Returns: The correction.
    fileprivate static func invalidMessage(_ text: String) -> String {
        "The `cursor` parameter (\(text)) is not a cursor of this list. Give the nextCursor of the result "
            + "before, with no change, or omit cursor to start at the first page."
    }

    /// The correction for a call that gives a `cursor` with an argument that
    /// the cursor holds already.
    ///
    /// - Parameter names: The names of the other arguments, in backticks.
    /// - Returns: The correction.
    fileprivate static func conflictMessage(with names: String) -> String {
        "The `cursor` parameter holds the place of the next page, thus give it with no \(names). "
            + "Give the same other arguments as the call before."
    }
}

/// Where one call of a list of the git capability starts: the ref of the
/// commit, and the number of items before the page.
struct GitPageStart: Equatable, Sendable {

    /// The ref of the commit: the `ref` argument, HEAD, or the sha of a
    /// cursor.
    let ref: String

    /// The number of items before the page.
    let skip: Int

    /// Reads the start of a call from its cursor, or from its `ref` and
    /// `skip` arguments.
    ///
    /// The cursor holds the commit and the place, thus a call that gives a
    /// cursor and a `ref` or a `skip` is a correction.
    ///
    /// - Parameters:
    ///   - ref: The `ref` argument, or `nil` for HEAD.
    ///   - skip: The `skip` argument, or `nil` for none. A list with no
    ///     `skip` argument gives `nil`.
    ///   - cursor: The `cursor` argument, or `nil` for the first page.
    /// - Returns: The start, or the correction for a cursor with a `ref` or a
    ///   `skip`, and for a text that is not a cursor.
    static func of(ref: String?, skip: Int?, cursor: String?) -> Result<GitPageStart, CorrectiveRejection> {
        guard let cursor else { return .success(GitPageStart(ref: ref ?? GitContext.defaultRef, skip: skip ?? 0)) }
        let held = [("ref", ref != nil), ("skip", skip != nil)].filter(\.1).map { "`\($0.0)`" }
        guard held.isEmpty else {
            let message = GitPageCursor.conflictMessage(with: held.joined(separator: " and "))
            return .failure(CorrectiveRejection(correctiveMessage: message))
        }
        guard let place = GitPageCursor(cursor) else {
            return .failure(CorrectiveRejection(correctiveMessage: GitPageCursor.invalidMessage(cursor)))
        }
        return .success(GitPageStart(ref: place.sha, skip: place.skip))
    }
}
