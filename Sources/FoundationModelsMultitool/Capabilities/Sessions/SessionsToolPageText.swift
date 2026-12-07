// `SessionsToolPageText` — the size of one page of the lists of the `sessions`
// tool: the sessions, the sessions of other agents, the messages and the turns
// of a session.
//
// No list has a page size of its own. A call with no `limit` gives the items
// that fit in the room of the call, and the next call that gives the rest. A
// call with a `limit` gives that count, and a text that does not fit gets the
// one cut of this package (`ModelTextRoom`). A call with no budget, for example
// a call of a snippet, has no limit, and gets each item.

import Foundation
import FoundationModelsExtras
import ULID

/// The text of one page of a list for the model.
struct SessionsToolPageText: Sendable, Equatable {
    /// What the mark of a cut tells when the count of the call does not fit.
    static let restOfCount = "To get the items that fit, and the next call for the rest, give no limit."

    /// What the mark of a cut tells when the first item does not fit.
    static let restOfItem = "The rest of this item does not fit in your context now."

    /// The full text.
    let text: String

    /// The sentence that names the call for the next items, or `nil` when no
    /// item follows. ``text`` has it already.
    let next: String?

    /// Gives the text of a page that fits in the room of the current call.
    ///
    /// When the token counter of the host or `page` fails, the text is the
    /// whole page (``ModelTextRoom/fit(_:in:cutting:)``).
    ///
    /// - Parameters:
    ///   - count: The number of the items that the call can give.
    ///   - hasLimit: True when the call names the count. The text then has each
    ///     of the items, or the mark of a cut.
    ///   - restOfItem: The sentence that tells how to read the rest of an item
    ///     that does not fit alone.
    ///   - whole: The page with each of the `count` items.
    ///   - page: Makes the page with the first items, from their number.
    /// - Returns: The text.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    static func fitted(
        count: Int, hasLimit: Bool, restOfItem: String = restOfItem, whole: SessionsToolPageText,
        page: (Int) async throws -> SessionsToolPageText
    ) async throws -> String {
        try await ModelTextRoom.fit(whole.text, in: ToolContext.current?.modelTextBudget) { room in
            guard !hasLimit, count > 1 else {
                return try await cut(
                    whole.text, telling: hasLimit ? restOfCount : whole.sentence(restOfItem: restOfItem), in: room)
            }
            if let found = try await longest(upTo: count, in: room, whole: whole, page: page) {
                return found
            }
            // The page with each item has no sentence of a next call, so it can be shorter than the first page.
            if try await room.holds(whole.text) {
                return whole.text
            }
            let first = try await page(1)
            return try await cut(first.text, telling: first.sentence(restOfItem: restOfItem), in: room)
        }
    }

    /// Finds the page with the most items that fits.
    ///
    /// The number of items doubles until a page does not fit, and the search
    /// then divides the range. Thus a long list does not make a count of all
    /// its text.
    ///
    /// - Parameters:
    ///   - count: The number of the items.
    ///   - room: The room of the call.
    ///   - whole: See ``fitted(count:hasLimit:restOfItem:whole:page:)``.
    ///   - page: See ``fitted(count:hasLimit:restOfItem:whole:page:)``.
    /// - Returns: The text, or `nil` when also one item does not fit.
    /// - Throws: The error of the token counter of the host, and of `page`.
    private static func longest(
        upTo count: Int, in room: ModelTextRoom, whole: SessionsToolPageText,
        page: (Int) async throws -> SessionsToolPageText
    ) async throws -> String? {
        var longest: String?
        var fitting = 0
        var tooMany = count + 1
        while fitting + 1 < tooMany {
            let doubled = min(max(fitting * 2, 1), count)
            let candidate = tooMany > count ? doubled : fitting + (tooMany - fitting) / 2
            let text = try await candidate == count ? whole.text : page(candidate).text
            if try await room.holds(text) {
                longest = text
                fitting = candidate
            } else {
                tooMany = candidate
            }
        }
        return longest
    }

    /// The text of the mark for an item that does not fit alone. It names the
    /// next call, because the cut removes the end of the page.
    ///
    /// - Parameter restOfItem: The sentence that tells how to read the rest of
    ///   the item.
    /// - Returns: The text.
    private func sentence(restOfItem: String) -> String {
        [restOfItem, next].compactMap(\.self).joined(separator: " ")
    }

    /// Cuts the text of a page that does not fit.
    ///
    /// - Parameters:
    ///   - text: The text of the page.
    ///   - sentence: The sentence that tells how to read the rest.
    ///   - room: The room of the call.
    /// - Returns: The text, with the mark of the cut when it is cut.
    /// - Throws: The error of the token counter of the host.
    private static func cut(_ text: String, telling sentence: String, in room: ModelTextRoom) async throws -> String {
        let part = ModelTextRoom.Part(text: text) { _ in sentence }
        return try await room.fitting([part]) { $0[0].text }[0].text
    }
}

/// The cursor of a page of `list sessions`: the place in the order of the
/// session ids, the newest first.
///
/// The next page has the sessions with an older id. The read compares the ids
/// and does not look for the session of the cursor. Thus the place is the same
/// when that session does not match any more, when nobody can see it any more,
/// and when no session has the id.
struct SessionListCursor: Sendable, Equatable {
    /// The id of the last session of the page before.
    let lastID: ULID

    /// Makes the cursor after a session.
    ///
    /// - Parameter lastID: The id of the last session of the page.
    init(after lastID: ULID) {
        self.lastID = lastID
    }

    /// Reads the cursor of a call.
    ///
    /// - Parameter text: The text of the argument, in any letter case.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_CURSOR` when the
    ///   text is not a cursor.
    init(_ text: String) throws(SessionsRefusal) {
        lastID = try SessionsToolInput.requiredULID(
            text, kind: .invalidCursor, corrective: SessionsToolText.externalInvalidCursor)
    }

    /// The text of the cursor.
    var text: String {
        lastID.ulidString
    }
}
