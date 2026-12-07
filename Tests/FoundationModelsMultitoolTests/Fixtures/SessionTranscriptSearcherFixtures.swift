import Foundation
import ULID

@testable import FoundationModelsMultitool

/// A fake ``SessionTranscriptSearcher``: it gives the same page for each
/// search, and it records each request, so a case can read what the
/// operation asked for.
actor RecordingTranscriptSearcher: SessionTranscriptSearcher {
    /// The page of each search.
    let page: SessionSearchPage

    /// Each request, the oldest first.
    private(set) var requests: [SessionSearchRequest] = []

    /// Makes the searcher.
    ///
    /// - Parameter page: The page of each search. The default is a page with
    ///   no session.
    init(page: SessionSearchPage = SessionSearchPage(sessions: [], nextCursor: nil, unavailableFolders: [])) {
        self.page = page
    }

    /// Records the request, and gives ``page``.
    ///
    /// - Parameter request: The request of the search.
    /// - Returns: ``page``.
    func search(_ request: SessionSearchRequest) async throws -> SessionSearchPage {
        requests.append(request)
        return page
    }
}

/// A fake ``SessionQuerySearcher``: it gives the same page for each search,
/// and it records the requests of its two ports apart, so a case can read
/// which port a search used.
actor RecordingQuerySearcher: SessionQuerySearcher {
    /// The page of each search.
    let page: SessionQueryPage

    /// The error of each search, or `nil` for a searcher that gives ``page``.
    let failure: (any Error)?

    /// Each request with the query of the registry, the oldest first.
    private(set) var queryRequests: [SessionQueryRequest] = []

    /// The number of the requests with ``SessionSearchQuery``.
    private(set) var transcriptRequestCount = 0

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

    /// Counts the request, and gives a page with no session.
    ///
    /// - Parameter request: The request of the search.
    /// - Returns: The page.
    func search(_ request: SessionSearchRequest) async throws -> SessionSearchPage {
        transcriptRequestCount += 1
        return SessionSearchPage(sessions: [], nextCursor: nil, unavailableFolders: [])
    }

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
}
