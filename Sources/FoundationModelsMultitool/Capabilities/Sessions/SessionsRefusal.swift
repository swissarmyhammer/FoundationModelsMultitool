// `SessionsRefusal` — a call that the shared rules of the `sessions` tool and
// of the `sessions` GraphQL endpoint refuse (MT-2, MT-10).
//
// The endpoint gives the corrective text of a refusal as the message of a coded
// error, with the code of the refusal in `extensions.code`. The tool answers
// the same text (session.md section 11.4). A code that each noun of the catalog
// contract has comes before the text of the tool, because an answer of a tool
// has no other place for it.

import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

/// A call that the shared rules of the `sessions` tool and endpoint refuse,
/// with the corrective text that tells how to correct the call.
///
/// The tool catches it and answers ``message``, after the code when
/// ``Kind/startsToolText`` is true; the endpoint gives it as a coded error.
struct SessionsRefusal: CodedError {
    /// What the call does wrong. The raw value is the code of the endpoint.
    enum Kind: String, CaseIterable, Sendable {
        /// A reference names nothing that the caller can use. A hidden session
        /// and a missing session give the same refusal.
        case notFound = "NOT_FOUND"

        /// The size of a page is below 1. The code is the one of
        /// ``PageError/pageSizeBelowOne``, which each other list gives.
        case invalidPageSize = "INVALID_PAGE_SIZE"

        /// An id argument is not a message id.
        case invalidMessageID = "INVALID_MESSAGE_ID"

        /// A page cursor is not a cursor that the endpoint gave, or it is too
        /// old.
        case invalidCursor = "INVALID_CURSOR"

        /// A message address is in no form, or in a form that the client
        /// cannot use.
        case invalidAddress = "INVALID_ADDRESS"

        /// A reference names more than one session (D199 (d)).
        case ambiguousReference = "AMBIGUOUS_REFERENCE"

        /// A value of the call is not valid, or a change of a session has no
        /// field to change. The message names the argument and its rule.
        case invalidSession = "INVALID_SESSION"

        /// The launcher knows no agent with the id.
        case unknownAgent = "UNKNOWN_AGENT"

        /// The server has no launcher, so it starts no session.
        case missingLauncher = "MISSING_LAUNCHER"

        /// The directory refused a start: for example a sub-agent deeper
        /// than the nesting bound, or more starts in one turn than the limit.
        case startRefused = "START_REFUSED"

        /// The session is in the Trash: a trash of it, or another call that
        /// needs a session that is not in the Trash.
        case trashedSession = "TRASHED_SESSION"

        /// The session of a restore or of an empty of the Trash is not in the
        /// Trash (D204 (c)).
        case notInTrash = "NOT_IN_TRASH"

        /// A reply answers a message from the user, not from a session.
        case userMessage = "USER_MESSAGE"

        /// A call of the agent that acts for its own session runs in no
        /// session.
        case missingCaller = "MISSING_CALLER"

        /// The server has no exporter, so it cannot export a session
        /// (D202 (g)).
        case missingExporter = "MISSING_EXPORTER"

        /// The exporter could not give the transcript of the session.
        case exportFailed = "EXPORT_FAILED"

        /// The server has no message source for the session, so it cannot
        /// count and read the messages of its transcript.
        case missingMessageSource = "MISSING_MESSAGE_SOURCE"

        /// The message source could not give the messages of the session.
        case readFailed = "READ_FAILED"

        /// The file of an export exists, and the call does not replace it.
        case fileExists = "FILE_EXISTS"

        /// The file of an export could not be written.
        case writeFailed = "WRITE_FAILED"

        /// The cut of a fork is not in the history of the source.
        case forkCutOutOfRange = "FORK_CUT_OUT_OF_RANGE"

        /// The server cannot fork a session.
        case forkUnsupported = "FORK_UNSUPPORTED"

        /// The server cannot import a session.
        case importUnsupported = "IMPORT_UNSUPPORTED"

        /// A session search query has no text, or a token of it has a wrong
        /// value (D207 (e)).
        case invalidQuery = "INVALID_QUERY"

        /// The server has no searcher, so it cannot search the transcripts
        /// of the sessions (D207 (g)).
        case missingSearcher = "MISSING_SEARCHER"

        /// The searcher could not search the transcripts of the sessions.
        case searchFailed = "SEARCH_FAILED"

        /// The server has no sharer, so it cannot share a session
        /// (D208 (k)).
        case sharingUnavailable = "SHARING_UNAVAILABLE"

        /// The session of a show, an edit or a remove of a share has no share.
        case notShared = "NOT_SHARED"

        /// The session of an add of a share has a share already.
        case shareExists = "SHARE_EXISTS"

        /// The sharer could not read, make, update or stop a share.
        case shareFailed = "SHARE_FAILED"

        /// The server has no reasoning effort host, so it cannot set the reasoning effort of a session.
        case reasoningEffortUnavailable = "REASONING_EFFORT_UNAVAILABLE"

        /// The reasoning effort host refused the value of a set, or could not set or read the effort.
        case reasoningEffortFailed = "REASONING_EFFORT_FAILED"

        /// The host cannot read the sessions of the source agent: it does not
        /// know the source, or the user gave no access to their folder.
        case noSourceAccess = "NO_SOURCE_ACCESS"

        /// The server has no external session host, so it cannot read or
        /// continue the sessions of other agents (D212).
        case externalSessionsUnavailable = "EXTERNAL_SESSIONS_UNAVAILABLE"

        /// The index of the external sessions has no session with the source
        /// and the id of the call.
        case unknownExternalSession = "UNKNOWN_EXTERNAL_SESSION"

        /// The working folder of the new session of a continue does not
        /// exist, or the host cannot write it.
        case folderUnavailable = "FOLDER_UNAVAILABLE"

        /// The external session host could not list, read or continue an
        /// external session.
        case externalSessionFailed = "EXTERNAL_SESSION_FAILED"

        /// Whether the text of the tool starts with the code: the code is a
        /// code of the catalog contract, which each noun has.
        var startsToolText: Bool {
            switch self {
            case .notFound, .invalidSession, .invalidQuery, .invalidCursor, .invalidPageSize: true
            default: false
            }
        }
    }

    /// The code of each kind, for the conformance check of EXTRAS-9 rule 8.
    static let codes = Kind.allCases.map(\.rawValue)

    /// What the call does wrong.
    let kind: Kind

    /// The corrective text: what is wrong, and how to correct the call.
    let message: String

    /// The other keys of `extensions`, for example the place of a problem in
    /// a query. Most refusals have none.
    let extensionFields: [String: Map]

    /// The code of the refusal, as `extensions.code` gives it.
    var code: String {
        kind.rawValue
    }

    /// Makes a refusal.
    ///
    /// - Parameters:
    ///   - kind: What the call does wrong.
    ///   - message: The corrective text.
    init(_ kind: Kind, _ message: String) {
        self.kind = kind
        self.message = message
        extensionFields = [:]
    }

    /// The refusal of a query that does not parse: the one error of the
    /// metadata registry, with its code `INVALID_QUERY`, its message, and the
    /// place of the problem (`start` and `end`) in `extensions`, as each noun
    /// gives it.
    ///
    /// - Parameter error: The error of the registry.
    init(query error: SearchQueryError) {
        kind = .invalidQuery
        message = error.message
        extensionFields = error.extensionFields
    }
}

/// A reply to a message that the session did not get. The tool answers its
/// corrective after `NOT_FOUND`; the endpoint gives the `NOT_FOUND` of the toolkit, so the
/// response does not tell that the message exists.
struct SessionsUnknownMessage: Error {
    /// The id of the message that the reply names.
    let id: MailID
}
