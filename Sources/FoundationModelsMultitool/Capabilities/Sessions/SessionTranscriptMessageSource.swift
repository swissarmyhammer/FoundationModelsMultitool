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
/// ``SessionsTool/init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:)`` and to
/// ``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:)``. With no source,
/// the `read session` operation gives a corrective that names
/// `export session`.
///
/// A message is one entry of the merge engine of FoundationModelsACP: the
/// parts that a stream gives for one agent response, or for one thought, are
/// one message. The number of a message comes from
/// ``SessionTranscriptMessage/numbers(of:isUnknown:)``.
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

    /// The number of the message in its session, from 1. It does not change
    /// when the transcript grows.
    public var number: Int

    /// The ACP id of the entry of the message.
    public var entryID: String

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
    ///   - entryID: The ACP id of the entry of the message.
    ///   - kind: The kind of the message.
    ///   - author: The author of the message, or `nil`.
    ///   - date: The date of the message, or `nil`.
    ///   - title: The title of the message, or `nil`.
    ///   - text: The full text of the message.
    public init(
        number: Int, entryID: String, kind: Kind, author: String?, date: Date?, title: String?, text: String
    ) {
        self.number = number
        self.entryID = entryID
        self.kind = kind
        self.author = author
        self.date = date
        self.title = title
        self.text = text
    }

    /// The number of each entry of a transcript: its position, from 1, among
    /// the entries of the merge engine that are not unknown.
    ///
    /// A server keeps private records in the same list as unknown entries,
    /// and a client does not have them. Thus an unknown entry has no number
    /// and takes none. This is the one place of the rule: a read and a search
    /// hit name a message with the same number.
    ///
    /// - Parameters:
    ///   - entries: The entries of the merge engine, in order.
    ///   - isUnknown: Tells if an entry has the kind `unknown`.
    /// - Returns: The number of each entry, or `nil` for an unknown entry, in
    ///   the order of `entries`.
    public static func numbers<Entry>(of entries: [Entry], isUnknown: (Entry) -> Bool) -> [Int?] {
        var lastNumber = 0
        return entries.map { entry in
            guard !isUnknown(entry) else {
                return nil
            }
            lastNumber += 1
            return lastNumber
        }
    }
}
