import Foundation
import Testing

@testable import FoundationModelsMultitool

/// A fake ``SessionQuerySearcher``: it gives the same page for each search,
/// and it records each request, so a case can read what the search asked for.
actor RecordingQuerySearcher: SessionQuerySearcher {
    /// The page of each search.
    let page: SessionQueryPage

    /// The error of each search, or `nil` for a searcher that gives ``page``.
    let failure: (any Error)?

    /// Each request, the oldest first.
    private(set) var queryRequests: [SessionQueryRequest] = []

    /// Makes the searcher.
    ///
    /// - Parameters:
    ///   - page: The page of each search. The default is ``emptyPage``.
    ///   - failure: The error of each search, or `nil` for none.
    init(page: SessionQueryPage = RecordingQuerySearcher.emptyPage, failure: (any Error)? = nil) {
        self.page = page
        self.failure = failure
    }

    /// A page with no session.
    static let emptyPage = SessionQueryPage(
        sessions: [], externalSessions: [], nextCursor: nil, unavailableFolders: [], unknownKeys: [])

    /// Records the request, and gives ``page`` or throws ``failure``.
    ///
    /// - Parameter request: The request of the search.
    /// - Returns: ``page``.
    /// - Throws: ``failure`` when the searcher has one.
    func search(_ request: SessionQueryRequest) async throws -> SessionQueryPage {
        queryRequests.append(request)
        if let failure {
            throw failure
        }
        return page
    }

    /// The one request that the searcher got.
    ///
    /// - Returns: The request.
    /// - Throws: An error when the searcher got no request.
    func onlyRequest() throws -> SessionQueryRequest {
        try #require(queryRequests.first)
    }
}
