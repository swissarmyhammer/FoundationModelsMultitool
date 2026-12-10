// What one session search asks for (D207 (d), (e)): the `search sessions`
// operation of the `sessions` tool and the `searchSessions` field of the
// `sessions` endpoint both turn their arguments into
// ``SessionSearchArguments``. ``SessionsVisibility`` then reads them into the
// request of the one port, ``SessionQuerySearcher``
// (`SessionQueryRequestReader.swift`).
//
// This file also holds the one reader of the folder of a search: the `folder:`
// term of the query or of the filter, and the `folder` argument.

import Foundation
import ULID

/// What one session search asks for, before the directory reads it.
struct SessionSearchArguments: Sendable {
    /// The text of the query, in the one query syntax of the metadata registry.
    let text: String

    /// The text of the filter, in the same syntax, or `nil` for no filter. A
    /// blank text is no filter.
    var filter: String? = nil

    /// The `folder` argument as written, or `nil`. `.` is the folder of the
    /// caller.
    var folder: String? = nil

    /// True to also search the sessions in the Trash (the `trashed`
    /// argument).
    var includeTrashed = false

    /// The most sessions of the page, or `nil` for the default.
    var limit: Int? = nil

    /// The folder of the tab or of the caller session, or `nil` when the
    /// call has none. Its sessions come first (D207 (d)), and a short id or
    /// a slug of `@<session>` looks in it first.
    var callerFolder: URL? = nil

    /// The one session whose hits the search gives, or `nil`.
    var session: ULID? = nil

    /// The cursor of the page, or `nil` for the first page.
    var cursor: String? = nil

    /// The time zone in which a day of `after:` and `before:` starts.
    var timeZone = TimeZone.current
}

extension SessionsVisibility {
    /// The path of the folder of the caller in a `folder:` token and in the
    /// `folder` argument.
    static let callerFolderPath = "."

    /// The folder of a `folder:` token or of a `folder` argument: the one
    /// reader of the folder of the search and of the import operations.
    ///
    /// - Parameters:
    ///   - path: The path as written: ``callerFolderPath``, an absolute path,
    ///     or a path that starts with `~`.
    ///   - callerFolder: The folder of the caller, or `nil`.
    ///   - outcome: The sentence of the corrective that tells what the call
    ///     did not do.
    ///   - parameter: The name of the argument or of the token. The default is
    ///     the `folder` argument.
    ///   - kind: The kind of the refusal. The default is `invalidSession`.
    /// - Returns: The folder.
    /// - Throws: ``SessionsRefusal`` for ``callerFolderPath`` in a call with
    ///   no caller folder, and for a relative path.
    static func requestFolder(
        _ path: String, callerFolder: URL?, outcome: String, parameter: String = SessionsToolText.folderParameter,
        kind: SessionsRefusal.Kind = .invalidSession
    ) throws(SessionsRefusal) -> URL {
        guard path.trimmingCharacters(in: .whitespacesAndNewlines) == callerFolderPath else {
            return try SessionsToolInput.absoluteFolder(path, parameter: parameter, kind: kind)
        }
        guard let callerFolder else {
            throw SessionsRefusal(kind, SessionsToolText.noCallerFolder(outcome, parameter: parameter))
        }
        return callerFolder
    }
}
