// The two small steps between this package and the search of the registry:
// a plain text as a query, and the record for an embedder that shares nothing.

import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Logging

extension MetadataSearcher where Item == APISurface.Entry {
    /// Searches the catalog with a plain text.
    ///
    /// The text is not parsed: it is one plain word term, so each character
    /// of it ranks and none of it is an operator. A task such as
    /// `"step 1) read x"` or `"fix error:x"` is thus never a syntax error and
    /// never a filter. A text with no character but space gives no entry,
    /// because the registry lists the full catalog for a query with no words.
    ///
    /// - Parameters:
    ///   - text: the plain text.
    ///   - limit: the maximum number of entries.
    ///   - visible: whether an entry with a path can be in the answer, or
    ///     `nil` for each entry. The registry applies it before the limit.
    /// - Returns: the entries, the best one first.
    /// - Throws: the error of the selection tier.
    func entries(
        forPlainText text: String, limit: Int, visible: (@Sendable (String) -> Bool)? = nil
    ) async throws -> [APISurface.Entry] {
        try await page(forPlainText: text, limit: limit, visible: visible).entries
    }

    /// Searches the catalog with a plain text, as
    /// ``entries(forPlainText:limit:visible:)`` does, and also gives the count
    /// of each match, so a caller that shows one page can say how many it
    /// does not show.
    ///
    /// - Parameters:
    ///   - text: the plain text.
    ///   - limit: the maximum number of entries.
    ///   - visible: whether an entry with a path can be in the answer, or
    ///     `nil` for each entry. The registry applies it before the limit.
    /// - Returns: the entries, the best one first, and the count of each
    ///   match of the search.
    /// - Throws: the error of the selection tier.
    func page(
        forPlainText text: String, limit: Int, visible: (@Sendable (String) -> Bool)? = nil
    ) async throws -> (entries: [APISurface.Entry], total: Int) {
        guard text.contains(where: { !$0.isWhitespace }) else { return ([], 0) }
        let query = SearchQuery(expression: .term(.init(text: text, test: .word)), timeZone: .current)
        let page = try await search(query: query, limit: limit, snippetLength: nil, visible: visible)
        return (page.hits.map(\.item), page.total)
    }
}

/// The embed of the tool catalog of a session.
enum CatalogEmbedding {
    /// Writes one log record when the vectors of the catalog are not shared.
    ///
    /// The registry shares the vectors of equal catalogs only between
    /// embedders with an equal `embeddingIdentity`, and reports nothing for an
    /// embedder with no identity. A host that gives such an embedder pays for
    /// the embed of the same catalog again in each session, and no error shows
    /// it. This record shows it one time for each session.
    ///
    /// - Parameter embedder: the embedder of the session, or `nil`. With `nil`
    ///   there is no embed and no record.
    static func reportIfNotShared(_ embedder: (any PooledEmbedding)?) {
        guard let embedder, embedder.embeddingIdentity == nil else { return }
        MultitoolTelemetry.logger.log(
            .catalogEmbeddingNotShared, level: .notice,
            metadata: [MultitoolTelemetry.LogMetadataKey.embedderType.rawValue: "\(type(of: embedder))"])
    }
}
