// The Pinned and Recent lists of the `sessions` GraphQL endpoint (MT-10,
// D118): the `pinnedSessions` and `recentSessions` queries.
//
// The pins and the last-use times are in the usage store of this server, and
// not beside the recordings, thus the two lists are local to one Mac (D118
// (e)). The endpoint reads them only through `SessionSummary.pinnedAt`,
// `SessionSummary.lastUsedAt` and the `pinned` filter and the `order` of
// `SessionQuery`. A client that opens a session marks it as used through the
// host (ACP `session/new` and `session/load`), not through this endpoint.
//
// `recentSessions` gives one `SessionPage` of the page standard of Extras
// (`first` with the default of `ListPaging`, `after`, and the four page
// fields), card 01M9DQFT8WXE5C8NKPH5Z90JYF. Its order is the recent order:
// the last use, the newest first, and then the session id, the newest first.
// The cursor is a keyset on that order: it holds the last-use time and the id
// of the last session of its page. A session that a client uses between two
// pages moves to the front, before the cursor, and no other session moves:
// - A session of an earlier page, or the session of the cursor, does not come
//   again on the next pages.
// - A session of a later page does not come on the next pages of this read,
//   because it is now before the cursor. A new read, from the first page,
//   gives it first.
// The next pages give each session that did not move one time.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - Resolvers

extension SessionsGraphResolver {
    /// The name of the Recent list in the identity of its cursors: the root
    /// field.
    static let recentListName = "recentSessions"

    /// The recent order: the last use, the newest first. Two sessions with the
    /// same last use come in the descending order of their ids. Each session
    /// of the Recent list has a last use.
    private static let lastUsedFirst = PageOrder<SessionsGraphSession>(descending: true) { session in
        .integer(lastUse(of: session))
    }

    /// The last use of a session, in milliseconds since 1970: the value of
    /// the session in the recent order.
    ///
    /// - Parameter session: The session.
    /// - Returns: The milliseconds, or 0 for a session with no last use,
    ///   which the Recent list does not hold.
    private static func lastUse(of session: SessionsGraphSession) -> Int64 {
        session.lastUsedAt?.millisecondsSince1970 ?? 0
    }

    /// Resolves `Query.pinnedSessions`: each pinned session that the viewer
    /// can see, in pin order, the first pin first.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the visibility.
    ///   - arguments: No argument.
    /// - Returns: The sessions.
    /// - Throws: An error of the directory.
    func pinnedSessions(
        context: SessionsGraphContext, arguments _: NoArguments
    ) async throws -> [SessionsGraphSession] {
        let query = SessionQuery(pinned: true, trashed: nil, includesRecorded: true, order: .pinOrder)
        return try await context.sessions.sessions(matching: query).map(SessionsGraphSession.init)
    }

    /// Resolves `Query.unreadableFolders`: the path of each recording root
    /// that the directory cannot list, for example a folder of another app
    /// that the sandbox does not permit (Testudo ^zzfv6c6). Each list passes
    /// over such a root and gives the sessions of the other roots, so a host
    /// can tell the user which folder it cannot read. Only the host (a call
    /// with no viewer) gets the paths: a session viewer gets none, because a
    /// folder of another session is not its fact.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the directory.
    ///   - arguments: No argument.
    /// - Returns: The paths, in the order of the roots.
    func unreadableFolders(
        context: SessionsGraphContext, arguments _: NoArguments
    ) async -> [String] {
        guard context.sessions.viewer == nil else { return [] }
        return await context.sessions.directory.unreadableRecordingRoots().map(\.path)
    }

    /// Resolves `Query.recentSessions`: one page of the sessions that a
    /// client opened on this server, with no pinned session, in the recent
    /// order (``lastUsedFirst``).
    ///
    /// A session that a client uses between two pages moves to the front,
    /// before the cursor, and no other session moves. A session of an
    /// earlier page, or the session of the cursor, does not come again on the
    /// next pages. A session of a later page does not come on the next pages
    /// of this read; a new read gives it first. The next pages give each
    /// session that did not move one time.
    ///
    /// The resolver reads each session of the list, because the page gives
    /// the `total` of the list. It removes each session with no last-use time,
    /// and sorts the rest by the last use and then the id, the largest first,
    /// so that the keyset of the cursor and the order of the list are one
    /// order.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the visibility.
    ///   - arguments: The page.
    /// - Returns: The page.
    /// - Throws: `INVALID_PAGE_SIZE` for a size below 1, `INVALID_CURSOR` for
    ///   a cursor of another list or a text that is not a cursor, or an error
    ///   of the directory.
    func recentSessions(
        context: SessionsGraphContext, arguments: PageArguments
    ) async throws -> Page<SessionsGraphSession> {
        let request = try arguments.request()
        let query = SessionQuery(pinned: false, trashed: nil, includesRecorded: true, order: .lastUsedFirst)
        let items = try await context.sessions.sessions(matching: query)
            .filter { $0.lastUsedAt != nil }
            .map(SessionsGraphSession.init)
            .sorted { (Self.lastUse(of: $0), $0.id.text) > (Self.lastUse(of: $1), $1.id.text) }
        return try ListPaging.page(
            of: items, id: \.id.text, order: Self.lastUsedFirst, request: request,
            list: PageList(Self.recentListName))
    }
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The `Query.pinnedSessions` field.
    ///
    /// - Returns: The field.
    static func pinnedSessionsField() -> SchemaField {
        Field("pinnedSessions", at: SessionsGraphResolver.pinnedSessions)
            .description(
                "The Pinned list of this server: each pinned session that you can see, the first pin first. "
                    + "updateSession with pinned changes it.")
    }

    /// The `Query.unreadableFolders` field.
    ///
    /// - Returns: The field.
    static func unreadableFoldersField() -> SchemaField {
        Field("unreadableFolders", at: SessionsGraphResolver.unreadableFolders)
            .description(
                "The path of each session folder of this server that it cannot read, for example a folder "
                    + "of another app that the sandbox does not permit. Each list leaves out its sessions "
                    + "and gives the sessions of the other folders.")
    }

    /// The `Query.recentSessions` field.
    ///
    /// - Returns: The field.
    static func recentSessionsField() -> SchemaField {
        Field(SessionsGraphResolver.recentListName, at: SessionsGraphResolver.recentSessions) {
            Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                .description(ListPaging.firstText)
            Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
        }
        .description(
            "One page of the Recent list of this server: the sessions that a client opened, the last use first. "
                + "A pinned session is not in it. A session that a client opens during the read moves to the "
                + "front, before the cursor, and no other session moves. If it was on a page that you read, the "
                + "next pages do not give it again. If it was on a later page, the next pages of this read do not "
                + "give it: read again from the first page to see it first.")
    }
}
