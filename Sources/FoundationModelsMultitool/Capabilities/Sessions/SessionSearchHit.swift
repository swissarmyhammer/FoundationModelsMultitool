// `SessionSearchHit` — one hit of the search of the session transcripts, and
// the one error of a searcher that has its own code (D207 (b), (c), (g)).
//
// This package does not link FoundationModelsACP or the index of the
// transcripts. The chunks, the index and the `MetadataSearcher` of the
// transcripts are in FoundationModelsACPAgent. The host gives the search
// through ``SessionQuerySearcher``, and each hit of its page has this form.

import Foundation

/// An error of a ``SessionQuerySearcher`` that has its own error code.
public enum SessionSearchError: Error, Sendable, Equatable {
    /// The searcher cannot use the cursor: it cannot read it, the cursor is too
    /// old, or the cursor belongs to a different query.
    case invalidCursor(String)
}

/// One hit in the transcript of a session: one matched chunk, or the session
/// item of the session.
public struct SessionSearchHit: Sendable, Equatable, Codable {
    /// The kind of a chunk of a transcript (D207 (a)), or the session item.
    public enum Kind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
        /// A prompt of the user.
        case user

        /// The messages of the agent in a turn.
        case agent

        /// A message from another session.
        case message

        /// A tool call: its title, its content, its terminal output and its
        /// patch text.
        case tool

        /// A plan: the text of its items.
        case plan

        /// The thoughts of the agent in a turn (Q64).
        case thought

        /// A match of the session item: the name, the slug, the tags, the
        /// folder, the agent, the recap and the last summary (D207 (c) (2)).
        case session
    }

    /// The entry id of the message that holds the snippet:
    /// `SessionEntry.ID.searchHitID` of FoundationModelsACP, the same text as
    /// ``SessionTranscriptMessage/entryID``. A read that starts at the hit gives
    /// it as `entry`, and it wins over ``messageNumber``.
    ///
    /// `nil` is no entry id: the hit is of the kind ``Kind/session``, which is
    /// in no message, or the message has no entry id, for example a plan with no
    /// plan id. A client then uses ``messageNumber`` as the offset of the read
    /// when the hit has one.
    ///
    /// An empty text is never a valid entry id, so the hit reads it as `nil`, in
    /// ``init(entryID:kind:author:date:snippet:ranges:terms:messageNumber:matchedKeys:)`` and
    /// in the decode.
    public var entryID: String?

    /// The kind of the matched chunk.
    public var kind: Kind

    /// The author of the chunk, or `nil` when it has none.
    public var author: String?

    /// The date of the chunk, or `nil` when it has none.
    public var date: Date?

    /// About 200 characters around the part of the chunk with the most query
    /// words.
    public var snippet: String

    /// The matched words, as ranges of character offsets in ``snippet``. Empty
    /// for a match with only the cosine signal.
    public var ranges: [Range<Int>]

    /// The matched words, for the marks of the transcript. Empty for a match
    /// with only the cosine signal.
    public var terms: [String]

    /// The number of the message that holds the snippet, with the rule of
    /// ``SessionTranscriptMessageSource``, so a read can start at the hit. A
    /// read gives a hit in a thought only when it includes the thoughts. `nil`
    /// when the searcher does not know the number, and for the session item.
    public var messageNumber: Int?

    /// The metadata keys that the hit matched, for example `title` or `tag`,
    /// in sorted order, so that the host can tell why a session matched.
    /// Empty when the hit matched no key.
    public var matchedKeys: [String]

    /// Makes a hit.
    ///
    /// - Parameters:
    ///   - entryID: The entry id of the message that holds the snippet, or `nil`
    ///     for none. An empty text is `nil`.
    ///   - kind: The kind of the matched chunk.
    ///   - author: The author of the chunk, or `nil`.
    ///   - date: The date of the chunk, or `nil`.
    ///   - snippet: The text around the matched words.
    ///   - ranges: The ranges of the matched words in `snippet`.
    ///   - terms: The matched words.
    ///   - messageNumber: The number of the message that holds the snippet, or
    ///     `nil`. The default is `nil`.
    ///   - matchedKeys: The metadata keys that the hit matched, in any order.
    ///     The hit sorts them. The default is no key.
    public init(
        entryID: String?,
        kind: Kind,
        author: String?,
        date: Date?,
        snippet: String,
        ranges: [Range<Int>],
        terms: [String],
        messageNumber: Int? = nil,
        matchedKeys: [String] = []
    ) {
        self.entryID = Self.validEntryID(entryID)
        self.kind = kind
        self.author = author
        self.date = date
        self.snippet = snippet
        self.ranges = ranges
        self.terms = terms
        self.messageNumber = messageNumber
        self.matchedKeys = matchedKeys.sorted()
    }

    /// The coded keys of a hit.
    private enum CodingKeys: String, CodingKey {
        case entryID, kind, author, date, snippet, ranges, terms, messageNumber, matchedKeys
    }

    /// Decodes a hit. An empty entry id is `nil`, and the matched keys are
    /// sorted, as in the initializer.
    ///
    /// - Parameter decoder: The decoder.
    /// - Throws: Each error of the decoder.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            entryID: try container.decodeIfPresent(String.self, forKey: .entryID),
            kind: try container.decode(Kind.self, forKey: .kind),
            author: try container.decodeIfPresent(String.self, forKey: .author),
            date: try container.decodeIfPresent(Date.self, forKey: .date),
            snippet: try container.decode(String.self, forKey: .snippet),
            ranges: try container.decode([Range<Int>].self, forKey: .ranges),
            terms: try container.decode([String].self, forKey: .terms),
            messageNumber: try container.decodeIfPresent(Int.self, forKey: .messageNumber),
            matchedKeys: try container.decode([String].self, forKey: .matchedKeys))
    }

    /// An entry id, or `nil` for no id and for an empty text, which is never a
    /// valid entry id.
    ///
    /// - Parameter entryID: The entry id as a host gives it.
    /// - Returns: The entry id, or `nil`.
    private static func validEntryID(_ entryID: String?) -> String? {
        entryID?.isEmpty == false ? entryID : nil
    }
}
