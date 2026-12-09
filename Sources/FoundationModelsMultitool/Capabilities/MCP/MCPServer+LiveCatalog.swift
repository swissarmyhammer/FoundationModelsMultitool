// `MCPServer+LiveCatalog` — the coalesced re-list a burst of
// `tools/list_changed` notifications starts.
//
// A behavioral port of the section `// MARK: - Live catalog: coalesced
// tools/list_changed re-list` of
// `../FoundationModelsMCP/Sources/FoundationModelsMCP/MCPServer.swift`:
// `handleToolListChangedNotification()`, `coalesceAndRelist()` and
// `relistOnce()`. eventplan.md § "Consolidation of the siblings": "an MCP
// `tools/list_changed` starts a full rebuild" — the snapshot this re-list
// emits on `catalogUpdates` is what that rebuild consumes.
//
// **Why one watcher, and why it re-checks.** A server that changes several
// tools at once sends several notifications back to back. The first one
// starts one watcher; every later one advances a generation counter the
// watcher reads back. The watcher re-lists at once, and again until a whole
// round trip completes with no new notification during it. It emits one
// snapshot when it ends.
//
// **The burst ends on an event, not on a time.** The source slept a
// coalesce window of 50 ms before its first re-list, a number with no
// source. A notification that arrives during a round trip joins the next
// round trip, thus the end of a round trip is the event that coalesces the
// notifications. A burst that ends after a round trip ended can start one
// more watcher, and one more snapshot. That costs one more `tools/list`,
// and each snapshot is whole, never a delta, thus a consumer reads the last
// one alone.
//
// **What cancellation does.** `disconnect()` cancels the watcher and clears
// its state, thus a notification on the next connection starts a watcher of
// its own. A cancelled watcher reads the cancel before each round trip and
// before its snapshot: it starts no more round trips and emits nothing. A
// round trip that was open at the disconnect gets the error of the
// disconnected client. The next connect discovers afresh.

import MCP

extension MCPServer {
    /// What one inbound `notifications/tools/list_changed` reaches: advances
    /// ``toolListChangedGeneration`` and, when no watcher is running, starts
    /// one.
    ///
    /// A burst that arrives back to back starts one watcher; every further
    /// notification only advances the generation, which the running watcher
    /// observes at the end of its round trip — so the notifications of a
    /// burst that arrive during a round trip produce one more round trip, and
    /// not one each.
    func handleToolListChangedNotification() {
        toolListChangedGeneration += 1
        resumeToolListChangedGenerationWaiters()
        record(.mcpToolListChanged, level: .debug)
        guard !isCoalescingToolListChanged else { return }
        isCoalescingToolListChanged = true
        coalescingWatcherNumber += 1
        let watcher = coalescingWatcherNumber
        coalescingTask = Task { await self.coalesceAndRelist(as: watcher) }
    }

    /// Re-lists until a whole round trip completes with no further
    /// notification during it, and emits one snapshot when the last round
    /// trip succeeded. It waits on no clock.
    ///
    /// The repeat-until-stable loop catches the notifications that arrive
    /// DURING a round trip — a real cross-actor exchange, never zero-latency,
    /// so a concurrently arriving notification has genuine room to reach
    /// ``handleToolListChangedNotification()`` before the loop re-checks the
    /// generation. A notification that arrived before this task ran is in the
    /// generation already, thus the first round trip reads its change.
    ///
    /// The task reads the cancel of a `disconnect()` before each round trip
    /// and before its snapshot: a cancelled task starts no more round trips
    /// and emits nothing.
    ///
    /// - Parameter watcher: The number of this watcher —
    ///   ``coalescingWatcherNumber`` when it started.
    private func coalesceAndRelist(as watcher: Int) async {
        var observedGeneration = toolListChangedGeneration
        var lastRelistSucceeded = false
        repeat {
            guard !Task.isCancelled else { break }
            observedGeneration = toolListChangedGeneration
            lastRelistSucceeded = await relistOnce()
        } while observedGeneration != toolListChangedGeneration
        finishCoalescing(of: watcher)
        if lastRelistSucceeded, !Task.isCancelled {
            emitCatalogSnapshot()
        }
    }

    /// Waits until ``toolListChangedGeneration`` reached `generation` — the
    /// event a test of the coalescing waits on in place of a poll of
    /// the count. Returns at once when the count already reached it.
    ///
    /// A transport drop or a `disconnect()` ends the stream of notifications
    /// that the wait counts, thus each of them ends the wait with a throw —
    /// also one that came before the call. A cancel of the calling task ends
    /// the wait with no throw, also a cancel that came before the call. The
    /// caller reads ``toolListChangedGeneration`` when it must know if the
    /// count came.
    ///
    /// Internal, for `@testable import`: no product code waits here.
    ///
    /// - Parameter generation: The count of `tools/list_changed`
    ///   notifications that ends the wait.
    /// - Throws: ``ConnectionHookWaitError/connectionEnded`` when a transport
    ///   drop or a `disconnect()` came before the count.
    func waitUntilToolListChangedGeneration(reaches generation: Int) async throws {
        try await suspendConnectionHookWait(
            unless: toolListChangedGeneration >= generation,
            throwingIf: isTransportDropped || state == .disconnected,
            in: { server, access in access(&server.toolListChangedGenerationWaiters) },
            detail: generation)
    }

    /// Resumes each wait of ``waitUntilToolListChangedGeneration(reaches:)``
    /// whose count ``toolListChangedGeneration`` reached.
    private func resumeToolListChangedGenerationWaiters() {
        let current = toolListChangedGeneration
        toolListChangedGenerationWaiters.resume(where: { $0 <= current }, with: .event)
    }

    /// Ends each wait of ``waitUntilToolListChangedGeneration(reaches:)``
    /// with ``ConnectionHookWaitEnd/connectionEnded`` — the step of a
    /// transport drop and of a `disconnect()`: no more notification comes on
    /// that connection.
    func endToolListChangedGenerationWaits() {
        toolListChangedGenerationWaiters.resumeAll(with: .connectionEnded)
    }

    /// Clears the watcher state ``handleToolListChangedNotification()`` set,
    /// so the next notification starts a new watcher — the one exit every
    /// path of `coalesceAndRelist(as:)` goes through.
    ///
    /// A watcher clears only its own state. After a `disconnect()` cleared
    /// it, a notification on the next connection can start a new watcher
    /// before the old one ends; the old one then leaves the state of the new
    /// one as it is.
    ///
    /// - Parameter watcher: The number of the watcher that ends.
    private func finishCoalescing(of watcher: Int) {
        guard watcher == coalescingWatcherNumber else { return }
        clearCoalescing()
    }

    /// Cancels the running watcher, when one runs, and clears its state: the
    /// step of a `disconnect()` and of a cancelled connect. A notification on
    /// the next connection then starts a watcher of its own.
    func endCoalescing() {
        coalescingTask?.cancel()
        clearCoalescing()
    }

    /// Clears the watcher state: no watcher runs.
    private func clearCoalescing() {
        isCoalescingToolListChanged = false
        coalescingTask = nil
    }

    /// Runs one discovery round trip and, on success, replaces
    /// ``discoveredTools``.
    ///
    /// A failure is logged and otherwise swallowed, and leaves
    /// ``discoveredTools`` and ``catalogEpoch`` as they were: unlike a
    /// failed `connect(via:)`, a transient `tools/list` failure mid-burst
    /// does not change ``state`` or fault the connection.
    ///
    /// The round trip reads the current client one time, at its start, and
    /// uses that client for each page. When a new connect replaced that
    /// client during the round trip, the result is dropped: the new connect
    /// discovers its own tools.
    ///
    /// - Returns: `true` when discovery succeeded and ``discoveredTools`` was
    ///   replaced; `false` when it failed and nothing changed.
    private func relistOnce() async -> Bool {
        do {
            guard let client else {
                throw MCPServerError.notReady(state)
            }
            let tools = try await discoverAllTools(on: client)
            guard self.client === client else {
                return false
            }
            discoveredTools = tools
            return true
        } catch {
            record(.mcpToolRelistFailed, level: .warning, metadata: MultitoolTelemetry.errorMetadata(of: error))
            return false
        }
    }
}
