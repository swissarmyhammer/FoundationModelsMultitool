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
- actor: claude-code
  id: 01m95tr9dvpqb3tfjn8y9139pd
  text: |-
    ### review — findings
    - evidence: `review sha e677d6f5~1..e677d6f5`: 1 finding (1 confirmed, 1 refuted). Sources/FoundationModelsMultitool/Capabilities/MCP/StdioServerProcess.swift:1088 (reuse/reuse).
    - next: implement the open item of `## Review Findings (2026-12-06 08:03)`. Remove the second close helper, and use `closeAll` for each per-list close in the file.
  timestamp: 2026-12-06T14:05:02.779379+00:00
- actor: claude-code
  id: 01m95trr9dp0x92yf5k3q6y3nf
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — StdioServerProcess.swift, StdioServerProcessTests.swift
    - test: green — swift test in the implement step, 3425 tests in 292 suites passed
    - commit: e677d6f5
    - review: findings — StdioServerProcess.swift:1088
  timestamp: 2026-12-06T14:05:17.997175+00:00
- actor: claude-code
  id: 01m95tyk1azgp2f982fe0q5dk2
  text: |-
    ### implement — changed
    - evidence: Sources/FoundationModelsMultitool/Capabilities/MCP/StdioServerProcess.swift. `swift test --filter 'StdioServerProcessTests|StdioCrashReapTests|MCPHandshakeDropTests'`: 36 tests in 3 suites passed. Full `swift test`: 3425 tests in 292 suites passed, exit 0, 0 compiler warnings (one SwiftPM build note "missing creator for mutated node" for the mlx bundle, not from this change).
    - what: deleted `StdioServerTransport.close(_:)`. `StdioServerProcess.closeAll(_:)` is now `fileprivate` (a sibling type calls it; `private` does not compile there), and its doc carries the no-retry reason. `closeDescriptorsWhenIdle()` and `deinit` call `StdioServerProcess.closeAll` with the raw values. The close-once behaviour stays: the lifecycle state still goes to `.closed` before the close, and `close` is not retried. The error behaviour does not change: `FileDescriptor.close()` does not retry on EINTR, and `close($0)` also does not.
    - whole file: the three spawn-error closes already use `closeAll`. The `posix_spawn_file_actions_addclose` loop registers a close in the child only; it is not a close in this process, thus it stays.
    - tests: a refactor with no behaviour change. The tests `releasingANeverConnectedTransportClosesBothHostDescriptors`, `releasingAConnectedTransportClosesBothHostDescriptorsByShutdown`, `disconnectClosesBothHostDescriptorsOfTheSpawn` and `disposeClosesBothHostDescriptorsOfANeverConnectedSpawn` cover each changed call site.
    - finding item flipped to `- [x]`.
    - next: review.
  timestamp: 2026-12-06T14:08:29.226805+00:00
- actor: claude-code
  id: 01m95v0vtn69fm6frc53avejzc
  text: |-
    ### review — clean
    - evidence: `review sha c2d56003~1..c2d56003`: 0 findings (0 confirmed, 0 refuted, 7 attempted, 0 failed). 1 file reviewed (StdioServerProcess.swift); 2 .kanban files not reviewed because of .reviewignore. The one item of `## Review Findings (2026-12-06 08:03)` is checked.
    - next: none. The task moved to done.
  timestamp: 2026-12-06T14:09:43.765713+00:00
- actor: claude-code
  id: 01m95v1a8sg5882v5ycnpe7vch
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — StdioServerProcess.swift (one close helper)
    - test: green — swift test in the implement step, 3425 tests in 292 suites passed
    - commit: c2d56003
    - review: clean — 0 findings; prior finding checked; task in done
  timestamp: 2026-12-06T14:09:58.553946+00:00
position_column: done
position_ordinal: ffffffffb280
title: StdioServerTransport released with no teardown keeps its two host fds
---
Found during ^bbteafx. The vended `StdioServerTransport` now closes its two host pipe fds at its first `disconnect()` or `dispose()`. A host that releases the transport with neither call (for example after only `StdioServerProcess.shutdown()`, as several tests of `StdioServerProcessTests` do) keeps the two fds for the life of the host. `MCPServer` always calls one of the two, thus the production path does not leak.

## What to do
- [x] Close the two fds in the `deinit` of `StdioServerTransport` when no teardown closed them. The read loop of the inner `StdioTransport` can still run at that time, thus the close must come after `inner.disconnect()` returned. `deinit` cannot `await`: find a form that does not leak an unstructured task, and that a test can observe with no time wait.
- [x] Add a test that shows the fds are closed after the last release of a transport that had no teardown.
- [x] Run the StdioServerProcessTests filter once and one full `swift test` once.

## Review Findings (2026-12-06 08:03)

> Scope: `review sha e677d6f5~1..e677d6f5` — reviewed the diffs only — lines this change added or modified. 2 file(s) reviewed, 4 not reviewed.

> 4 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 4 file(s)

- [x] `Sources/FoundationModelsMultitool/Capabilities/MCP/StdioServerProcess.swift:1088` `reuse/reuse` — The new `private static func close(_ descriptors: [FileDescriptor])` repeats the job of the existing `closeAll(_ fds: [Int32])` at line 498, which already closes each descriptor of a list in this process. The new function only differs in its element type. Two parallel per-list close helpers in one file can diverge, and a later fix would need to be made in both. Extend `closeAll` instead of adding a second helper. For example, call `closeAll(descriptors.map(\.rawValue))` from `closeDescriptorsWhenIdle()` and from the `deinit` of `StdioServerTransport`, and delete the new `close(_:)`. If the typed `FileDescriptor` API is wanted, generalize `closeAll` over the element type, or add a thin overload that maps to raw values and calls `closeAll`.