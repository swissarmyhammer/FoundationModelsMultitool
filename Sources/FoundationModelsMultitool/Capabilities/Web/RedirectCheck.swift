// `RedirectCheck` — the redirect hook of one request of `WebFetcher`.
//
// The hook follows each hop wherever it goes. It stops a loop at its first
// repeated URL, and it stops the chain after the hop limit. A stopped chain is
// a failure in the files vocabulary (`WebFetchFailure`).

import Foundation
import Synchronization

/// The redirect hook for one request of `WebFetcher`: the hop count must stay
/// at or below the limit, and a hop back to a URL of the chain is a loop.
///
/// A refused hop is not followed, and the check cancels the task. The
/// fetcher then reads ``failure`` in place of the cancel error.
///
/// `URLSession` also stops a chain after 20 hops, the limit of the Fetch
/// standard, before it asks this check about hop 21. The fetcher reads that
/// error as ``WebFetchFailure/tooManyRedirects(url:limit:)`` too. Thus a
/// host limit above 20 has no effect.
final class RedirectCheck: NSObject, URLSessionTaskDelegate, Sendable {
    /// The maximum number of hops.
    private let limit: Int

    /// The URL of the first request, for the failure text.
    private let origin: String

    /// The state of the chain of one request.
    private struct ChainState {
        /// The number of hops so far.
        var hops = 0

        /// The URL of each request of the chain: the first request and each
        /// hop.
        var visited: Set<String>

        /// The failure of the first refused hop.
        var failure: WebFetchFailure?
    }

    /// The hops so far, and the failure of the first refused hop.
    private let state: Mutex<ChainState>

    /// Makes the check for one request.
    ///
    /// - Parameters:
    ///   - limit: The maximum number of hops.
    ///   - origin: The URL of the first request.
    init(limit: Int, origin: String) {
        self.limit = limit
        self.origin = origin
        state = Mutex(ChainState(visited: [origin]))
    }

    /// The failure of the refused hop, or `nil` when no hop was refused.
    var failure: WebFetchFailure? {
        state.withLock { $0.failure }
    }

    /// Counts the hop. A hop back to a URL of the chain is refused first. RFC
    /// 9110, section 15.4: a client SHOULD detect cyclical redirections.
    ///
    /// - Parameters:
    ///   - session: The session of the request.
    ///   - task: The task of the request.
    ///   - response: The redirect response.
    ///   - request: The request of the next hop.
    /// - Returns: `request` when the hop is followed, else `nil`.
    func urlSession(
        _: URLSession, task: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        let hop = request.url?.absoluteString ?? ""
        let (hops, isNew) = state.withLock { state in
            state.hops += 1
            return (state.hops, state.visited.insert(hop).inserted)
        }
        guard isNew else {
            return refuse(.redirectLoop(url: origin, repeated: hop), task: task)
        }
        guard hops <= limit else {
            return refuse(.tooManyRedirects(url: origin, limit: limit), task: task)
        }
        return request
    }

    /// Keeps `failure`, stops the redirect, and cancels the task.
    ///
    /// - Parameters:
    ///   - failure: The failure of the hop.
    ///   - task: The task of the request.
    /// - Returns: `nil`, which tells the session not to follow the hop.
    private func refuse(_ failure: WebFetchFailure, task: URLSessionTask) -> URLRequest? {
        state.withLock { $0.failure = $0.failure ?? failure }
        task.cancel()
        return nil
    }
}
