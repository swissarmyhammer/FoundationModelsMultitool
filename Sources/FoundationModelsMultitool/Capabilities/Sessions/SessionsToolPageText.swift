// `SessionsToolPageText` — the size of one page of the lists of the `sessions`
// tool: the sessions, the sessions of other agents, the messages and the turns
// of a session.
//
// A list or a read with no `limit` gives a page of 10 (the decision of the
// user of 2026-12-07). A page that does not fit gives its first
// items that fit, and the next call starts at the first item that it does not
// give. A call with no budget, for example a call of a snippet, gets the whole
// page.

import Foundation
import FoundationModelsExtras
import ULID

/// The text of one page of a list for the model.
struct SessionsToolPageText: Sendable, Equatable {
    /// What the mark of a cut tells when the first item does not fit.
    static let restOfItem = "The rest of this item does not fit in your context now."

    /// The number of items of the first page that the search tries.
    private static let firstCandidate = 1

    /// Each step of the search multiplies the number of items by this number
    /// until a page does not fit, and then divides the range by it.
    private static let searchFactor = 2

    /// The full text.
    let text: String

    /// The sentence that names the call for the next items, or `nil` when no
    /// item follows. ``text`` has it already.
    let next: String?

    /// An error of `page`: the error of the call, and not of the token
    /// counter.
    private struct PageFailure: Error {
        /// What `page` threw.
        let error: any Error
    }

    /// Gives the text of a page that fits in the room of the current call.
    ///
    /// The page has the most of its first items that fit, and the call for
    /// the next items. When also the first item does not fit, its text is cut,
    /// and the mark names the next call.
    ///
    /// When the token counter of the host fails, the text is the whole page
    /// (``ModelTextRoom/fit(_:in:cutting:)``).
    ///
    /// - Parameters:
    ///   - count: The number of the items of the page.
    ///   - restOfItem: The sentence that tells how to read the rest of an item
    ///     that does not fit alone.
    ///   - whole: The page with each of the `count` items.
    ///   - page: Makes the page with the first items, from their number.
    /// - Returns: The text.
    /// - Throws: What `page` throws, and `CancellationError` when the task of
    ///   the call is cancelled.
    static func fitted(
        count: Int, restOfItem: String = restOfItem, whole: SessionsToolPageText,
        page: @escaping (Int) async throws -> SessionsToolPageText
    ) async throws -> String {
        let reading = { (number: Int) async throws -> SessionsToolPageText in
            do {
                return try await page(number)
            } catch let error as CancellationError {
                throw error
            } catch {
                throw PageFailure(error: error)
            }
        }
        let outcome: Result<String, any Error> = try await ModelTextRoom.fit(
            .success(whole.text), in: ToolContext.current?.modelTextBudget
        ) { room in
            do {
                return .success(
                    try await fittedText(count: count, restOfItem: restOfItem, whole: whole, in: room, page: reading))
            } catch let failure as PageFailure {
                return .failure(failure.error)
            }
        }
        return try outcome.get()
    }

    /// The text of a page in a room that is known.
    ///
    /// - Parameters:
    ///   - count: See ``fitted(count:restOfItem:whole:page:)``.
    ///   - restOfItem: See ``fitted(count:restOfItem:whole:page:)``.
    ///   - whole: See ``fitted(count:restOfItem:whole:page:)``.
    ///   - room: The room of the call.
    ///   - page: See ``fitted(count:restOfItem:whole:page:)``.
    /// - Returns: The text.
    /// - Throws: The error of the token counter of the host, and of `page`.
    private static func fittedText(
        count: Int, restOfItem: String, whole: SessionsToolPageText, in room: ModelTextRoom,
        page: (Int) async throws -> SessionsToolPageText
    ) async throws -> String {
        guard count > 1 else {
            return try await cut(whole.text, telling: whole.sentence(restOfItem: restOfItem), in: room)
        }
        if let found = try await longest(upTo: count, in: room, whole: whole, page: page) {
            return found
        }
        let first = try await page(firstCandidate)
        // The page with each item has no sentence of a next call. It can fit when the first page does not only
        // when it is not longer, so no count reads the text of each item for nothing.
        if whole.text.utf16.count <= first.text.utf16.count, try await room.holds(whole.text) {
            return whole.text
        }
        return try await cut(first.text, telling: first.sentence(restOfItem: restOfItem), in: room)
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
    ///   - whole: See ``fitted(count:restOfItem:whole:page:)``.
    ///   - page: See ``fitted(count:restOfItem:whole:page:)``.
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
            let grown = min(max(fitting * searchFactor, firstCandidate), count)
            let candidate = tooMany > count ? grown : fitting + (tooMany - fitting) / searchFactor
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

/// The cursor of a page of `read session` and of `read external session`: the
/// place of the next message, or of the next turn.
///
/// A transcript only grows, so the place of a message or of a turn stays. The
/// model sees the cursor as one opaque text.
enum TranscriptCursor: Sendable, Equatable {
    /// The number of the next message, from 1.
    case message(Int)

    /// The number of the next turn, from 1.
    case turn(Int)

    /// The first letter of the text of a cursor of a message.
    private static let messageMark: Character = "m"

    /// The first letter of the text of a cursor of a turn.
    private static let turnMark: Character = "t"

    /// Reads the cursor of a call.
    ///
    /// - Parameter text: The `cursor` argument, or `nil`. A text with only
    ///   space is no cursor.
    /// - Returns: The cursor, or `nil` for no cursor.
    /// - Throws: ``SessionsRefusal`` with the code `INVALID_CURSOR` when the
    ///   text is not a cursor of a read.
    static func read(_ text: String?) throws(SessionsRefusal) -> TranscriptCursor? {
        guard let text = SessionsToolInput.nonBlank(text) else {
            return nil
        }
        guard let mark = text.first, let number = Int(text.dropFirst()), number >= 1 else {
            throw SessionsRefusal(.invalidCursor, SessionsToolText.transcriptInvalidCursor(text))
        }
        switch mark {
        case messageMark: return .message(number)
        case turnMark: return .turn(number)
        default: throw SessionsRefusal(.invalidCursor, SessionsToolText.transcriptInvalidCursor(text))
        }
    }

    /// The text of the cursor.
    var text: String {
        switch self {
        case .message(let number): "\(Self.messageMark)\(number)"
        case .turn(let number): "\(Self.turnMark)\(number)"
        }
    }

    /// The number of the next message, or `nil` for a cursor of a turn.
    var message: Int? {
        if case .message(let number) = self { number } else { nil }
    }

    /// The number of the next turn, or `nil` for a cursor of a message.
    var turn: Int? {
        if case .turn(let number) = self { number } else { nil }
    }
}
