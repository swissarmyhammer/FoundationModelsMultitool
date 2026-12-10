// The list of the `sessions` GraphQL endpoint: the `sessions` query, which
// gives one `SessionPage` of the page standard of Extras (`first` with the
// default of `ListPaging`, `after`, and the four page fields), card
// 01M98A8HVE0Z6WPPV6E1FF5WEC.
//
// The list holds each session of the directory: live, recorded and in the
// Trash. Its `filter` is the one query text of the metadata registry, and
// `SearchQuery.listPage` parses it, tests each session as a
// `SearchableSession` of the registry, and puts the filter in the identity of
// the list. So the default of the registry hides a session in the Trash, and
// only a filter that names `trashed` (`is:trashed`) shows it.
//
// The order is the order of the session ids, the newest first. The cursor is
// a keyset on the id, so a session that starts during a read comes before the
// cursor and does not move the next pages.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Graphiti

// MARK: - Resolver

extension SessionsGraphResolver {
    /// The name of the list in the identity of its cursors: the root field.
    static let sessionsListName = "sessions"

    /// The order of the list: the session ids, the newest first. A session id
    /// is a ULID, and the text order of ULIDs is their time order.
    private static let newestFirst = PageOrder<SearchableSession>(descending: true) { session in
        .text(session.id)
    }

    /// Resolves `Query.sessions`: one page of the sessions that match the
    /// filter, the newest first.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the visibility.
    ///   - arguments: The filter and the page.
    /// - Returns: The page.
    /// - Throws: `INVALID_PAGE_SIZE` for a size below 1, `INVALID_QUERY` for a
    ///   filter that does not parse, `INVALID_CURSOR` for a cursor of another
    ///   filter or a text that is not a cursor, or an error of the directory.
    func sessions(
        context: SessionsGraphContext, arguments: SessionsGraphSessionsArguments
    ) async throws -> Page<SessionsGraphSession> {
        let request = try PageRequest(size: arguments.first, cursor: arguments.after)
        let items = try await context.sessions.eachSession().map(SearchableSession.init).sorted { $0.id > $1.id }
        let page = try FoundationModelsMetadataRegistry.SearchQuery.listPage(
            of: items, filter: arguments.filter, order: Self.newestFirst, request: request,
            list: Self.sessionsListName)
        return page.map { SessionsGraphSession($0.summary) }
    }
}

// MARK: - Schema

extension SessionsGraphAPI {
    /// The keys of the agent of a session (`agent`, `agent.id` and
    /// `agent.name`), as `SearchMetadata.noun(_:id:name:)` of the metadata
    /// registry makes them. Only the keys are used: the id and the name are
    /// examples, and a name that is not blank gives the key `agent.name`.
    private static let agentKeys = SearchMetadata.noun(
        SearchableSession.agentNoun, id: SearchableSession.agentNoun, name: SearchableSession.agentNoun
    ).keys.sorted()

    /// The keys of `SearchableSession` of the metadata registry, for the text
    /// of a filter: each key of its table, except the dates.
    private static let sessionKeys =
        [SearchMetadata.Key.name, SearchableSession.Key.title] + agentKeys
        + [
            SearchableSession.Key.workingDirectory, SearchMetadata.Key.tags, SearchableSession.Key.kind,
            SearchableSession.Key.state, SearchableSession.Key.origin, SearchableSession.Key.parentID,
            SearchableSession.Key.startedBy, SearchMetadata.Key.trashed,
        ]

    /// The keys of `SearchableSession` whose values are dates.
    private static let sessionDateKeys = [
        SearchMetadata.Key.created, SearchMetadata.Key.updated, SearchableSession.Key.pinnedAt,
        SearchableSession.Key.lastUsedAt,
    ]

    /// The text of the argument `filter` of `Query.sessions`. It names the
    /// keys of `SearchableSession`.
    static let sessionsFilterText =
        "Optional. Only the sessions that match this query; none gives each session that is not in the "
        + "Trash, and `is:trashed` gives the Trash. " + CatalogListFilter.refusalText
        + FoundationModelsMetadataRegistry.SearchQuery.syntaxText(keys: sessionKeys, dateKeys: sessionDateKeys)

    /// The `Query.sessions` field.
    ///
    /// - Returns: The field.
    static func sessionsField() -> SchemaField {
        Field(SessionsGraphResolver.sessionsListName, at: SessionsGraphResolver.sessions) {
            Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                .description(ListPaging.firstText)
            Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
            Argument(PageList.filterArgument, at: \.filter).description(sessionsFilterText)
        }
        .description(
            "One page of the sessions on this server, live and recorded, the newest first. A session that starts "
                + "during the read comes before the cursor, thus the next pages do not move.")
    }

    /// The `SessionPage` type: the page type of Extras for the `Session`
    /// items, with the four page fields and their texts.
    ///
    /// - Returns: The type.
    static func sessionPageType() -> SchemaType {
        let page: Graphiti.`Type`<SessionsGraphResolver, SessionsGraphContext, Page<SessionsGraphSession>> =
            GraphQLPage.objectType(of: SessionsGraphSession.self, itemType: SessionsGraphSession.typeName)
        return page.description("One page of the sessions on this server.")
    }
}
