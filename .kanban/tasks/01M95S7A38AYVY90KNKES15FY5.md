---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m95tae0v368wvbm5wqsrpy7e
  text: |-
    Research:
    - At the deinit of `StdioServerTransport`, no `connect()` or `send(_:)` can be in flight: each one holds the actor. Thus `descriptorUsers` is 0 and the lifecycle is `.open` (no teardown) or `.closed`.
    - The sdk `StdioTransport.connect()` starts `Task { await readLoop() }`. That task holds the inner transport. The loop reads while `isConnected`, and polls each 10 ms on EAGAIN. Thus, after a connect, the inner transport and its read loop live after the wrapper is gone. A close in deinit is safe only when the inner transport never connected.
    - Plan: (1) never connected: close the two fds in deinit at once. (2) connected: deinit starts one task that does `await inner.disconnect()` and then closes. The task does not capture self. `ProcessState` keeps the handle of the task, and its `terminateCurrent()` (thus `shutdown()` and `respawn()`) awaits each kept task. Thus no task leaks, and a test sees the close after `shutdown()` with no time wait.
    - Tests in the target that spawn and only call `shutdown()`: all in StdioServerProcessTests; none of them connects the transport (the Client tests disconnect through `withConnection`). Thus case (1) covers them. ToolModeMCPTests disconnects through `MCPTestSupport.withConnection`.
  timestamp: 2026-12-06T13:57:28.731367+00:00
- actor: claude-code
  id: 01m95tkk8tftsf1gjsyqbf5w0s
  text: |-
    ### implement — changed
    - evidence: Sources/FoundationModelsMultitool/Capabilities/MCP/StdioServerProcess.swift, Tests/FoundationModelsMultitoolTests/StdioServerProcessTests.swift. RED: the 2 new tests failed on `held.allSatisfy(Self.isReleased)`. GREEN: 2/2. `swift test --filter StdioServerProcessTests`: 30 tests in 1 suite passed. Full `swift test`: 3425 tests in 292 suites passed, 0 compiler warnings.
    - what: `StdioServerTransport.deinit` closes the two host fds when no teardown ran. Never connected: close at once. Connected: a task does `await inner.disconnect()` and then the close; the task does not capture the actor, and `ProcessState.keepDeferredClose(_:)` keeps its handle. `ProcessState.terminateCurrent()` (thus `shutdown()` and `respawn()`) awaits each kept task first. A new `innerConnected` flag tells the two cases apart. The close of the teardown paths and of deinit is one static `close(_:)`.
    - tests: `releasingANeverConnectedTransportClosesBothHostDescriptors` (sync check after the release), `releasingAConnectedTransportClosesBothHostDescriptorsByShutdown` (check after `shutdown()`). Device+inode or EBADF check, no time wait.
    - next: review.
  timestamp: 2026-12-06T14:02:29.018214+00:00
position_column: doing
position_ordinal: '8180'
title: StdioServerTransport released with no teardown keeps its two host fds
---
Found during ^bbteafx. The vended `StdioServerTransport` now closes its two host pipe fds at its first `disconnect()` or `dispose()`. A host that releases the transport with neither call (for example after only `StdioServerProcess.shutdown()`, as several tests of `StdioServerProcessTests` do) keeps the two fds for the life of the host. `MCPServer` always calls one of the two, thus the production path does not leak.

## What to do
- [x] Close the two fds in the `deinit` of `StdioServerTransport` when no teardown closed them. The read loop of the inner `StdioTransport` can still run at that time, thus the close must come after `inner.disconnect()` returned. `deinit` cannot `await`: find a form that does not leak an unstructured task, and that a test can observe with no time wait.
- [x] Add a test that shows the fds are closed after the last release of a transport that had no teardown.
- [x] Run the StdioServerProcessTests filter once and one full `swift test` once.