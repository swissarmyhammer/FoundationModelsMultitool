// `SessionTranscriptMessageSource` — the messages of the transcript of a
// session, which the host gives.
//
// This package does not link FoundationModelsACP. The merge engine of the
// session updates is in FoundationModelsACP, and the history of a session is
// in FoundationModelsACPAgent. Thus the host gives the messages through this
// protocol, and the `read session` operation of the `sessions` tool and the
// `messages` field of a session in the `sessions` endpoint call it. This
// package selects the page (``TranscriptPage``), so that the tool and the
// endpoint have one rule.

import Foundation
import FoundationModelsExtras
import ULID

/// Gives the messages of the transcript of a session.
///
/// A host gives one to
/// ``SessionsTool/init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:reasoningEffortHost:)`` and to
/// ``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:reasoningEffortHost:)``. With no source,
/// the `read session` operation gives a corrective that names
/// `export session`.
///
/// A message is one entry of the merge engine of FoundationModelsACP: the
/// parts that a stream gives for one agent response, or for one thought, are
/// one message.
///
/// The host gives the number of each message, and this package does not
/// calculate it. The number is the position of the entry, from 1, among all
/// the entries of the transcript that are not unknown. It is not a position in
/// a page, and a thought also takes a number. An unknown entry is a private
/// record of the server: it has no number and is not a message. The one owner
/// of this rule is `SessionEntry.messageNumbers(of:)` of FoundationModelsACP.
/// The host calls it for the messages of this source and for
/// ``SessionSearchHit/messageNumber``, so that a read and a search hit name a
/// message with the same number.
///
/// The host also gives the entry id of each message
/// (``SessionTranscriptMessage/entryID``). It is the text form
/// `SessionEntry.ID.searchHitID` of FoundationModelsACP, `<kind>:<wire id>`, and
/// ``SessionSearchHit/entryID`` is the same text. The same message has the same
/// entry id in each read and in each search hit, also after a restart and a
/// resume. The host must never use an entry id again for another message. When
/// the entry has no such id, the entry id is `nil`, and only the number names
/// the message.
///
/// The number is not enough to find a message later: a history file from an
/// earlier build gets another order on a resume, and the numbers then change.
/// Thus a read can start at an entry id:
///
/// - The entry id wins over a number, and the answer tells the number that the
///   entry has now. The next page starts at a number.
/// - When no message has the entry id, the read gives no message, also when the
///   call has a valid number. An entry id that is not stable thus makes each
///   saved search hit useless. An entry id that the host uses again for another
///   message gives that other message, and no check can find this fault.
/// - A message whose entry id is `nil` is never the start of such a read.
/// - When more than one message has the entry id, the read starts at the first
///   one. An entry id must thus be unique in its session.
public protocol SessionTranscriptMessageSource: Sendable {
    /// The messages of a session of this server.
    ///
    /// - Parameter session: The id of the session.
    /// - Returns: Each message, the thoughts too, in the order of their
    ///   numbers.
    /// - Throws: An error when the host does not keep the history of the
    ///   session, or cannot read it.
    func messages(of session: ULID) async throws -> [SessionTranscriptMessage]

    /// The messages of a session of another agent.
    ///
    /// - Parameter session: The external session.
    /// - Returns: Each message, as ``messages(of:)`` gives them, or `nil` when
    ///   the host cannot count the messages of an external session. The
    ///   default is `nil`.
    /// - Throws: `ExternalSessionError` for a source with no access and for an
    ///   unknown session, and each other error when the host cannot read the
    ///   session.
    func messages(ofExternal session: ExternalSessionID) async throws -> [SessionTranscriptMessage]?
}

extension SessionTranscriptMessageSource {
    /// Gives `nil`: the host cannot count the messages of an external
    /// session.
    ///
    /// - Parameter session: The external session.
    /// - Returns: `nil`.
    public func messages(ofExternal session: ExternalSessionID) async throws -> [SessionTranscriptMessage]? {
        nil
    }
}

/// One message of the transcript of a session: the line of a transcript.
public struct SessionTranscriptMessage: Sendable, Equatable, Codable {
    /// The kind of a message.
    public enum Kind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
        /// A message of the user.
        case user

        /// A response of the agent.
        case agent

        /// A message from or to another session.
        case message

        /// A tool call with its output, or a terminal of the agent.
        case tool

        /// A plan.
        case plan

        /// A thought of the agent.
        case thought

        /// A compaction of the context, with its summary.
        case compaction
    }

    /// The number of the message in its session, from 1, as
    /// ``SessionTranscriptMessageSource`` tells. It does not change when the
    /// transcript grows. It can change when the host writes the history again.
    public var number: Int

    /// The entry id of the message: `SessionEntry.ID.searchHitID` of
    /// FoundationModelsACP, unique in its session and stable, as
    /// ``SessionTranscriptMessageSource`` tells. `nil` for an entry with no
    /// stable id.
    public var entryID: String?

    /// The kind of the message.
    public var kind: Kind

    /// The author of the message, or `nil` when it has none.
    public var author: String?

    /// The date of the message, or `nil` when it has none.
    public var date: Date?

    /// The title of the message, for example the title of a tool call, or
    /// `nil` when it has none.
    public var title: String?

    /// The full text of the message.
    public var text: String

    /// Makes a message.
    ///
    /// - Parameters:
    ///   - number: The number of the message in its session, from 1.
    ///   - entryID: The entry id of the message, or `nil` for an entry with no
    ///     stable id.
    ///   - kind: The kind of the message.
    ///   - author: The author of the message, or `nil`.
    ///   - date: The date of the message, or `nil`.
    ///   - title: The title of the message, or `nil`.
    ///   - text: The full text of the message.
    public init(
        number: Int, entryID: String?, kind: Kind, author: String?, date: Date?, title: String?, text: String
    ) {
        self.number = number
        self.entryID = entryID
        self.kind = kind
        self.author = author
        self.date = date
        self.title = title
        self.text = text
    }
}
