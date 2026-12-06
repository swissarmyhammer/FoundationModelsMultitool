---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m95rvdmwgc78kd7c6knfb8z3
  text: |-
    Research done.
    - The read loop of the sdk `StdioTransport` reads in a synchronous call on its own actor. After each suspension (the 10 ms sleep on EAGAIN) it examines `isConnected` before the next read. Thus, when `inner.disconnect()` returns, the loop cannot read again. A close after that call is safe.
    - Two other paths can still touch the fds: an `inner.send` that waits in its EAGAIN sleep (it does not examine `isConnected` again before it writes), and an `inner.connect` that a teardown overtakes (the inner disconnect can arrive first, and connect then starts a new loop). The fix counts these calls in flight and closes the fds only when the count is zero after the teardown.
    - ShellRunner: it spawns through `Subprocess.run` with `.sequence` output. swift-subprocess closes a sequence fd when its iterator reads the end, and its `cancelAsyncIO` ends the reads when the child exits, also when a grandchild holds the pipe. A probe test (removed after the run) ran 20 runs each of `echo hi`, `echo hi; (sleep 3) &`, `exit 3`, and 10 cancelled `sleep 2` runs: the fd count grew by 0 in each case. No other spawn site exists in Sources.
    - Pipe ends on macOS have a unique st_ino. Thus the test can tell a closed fd from a fd number that a later open took.
  timestamp: 2026-12-06T13:31:48.252510+00:00
- actor: claude-code
  id: 01m95sfh9n106ydryc58gnbrq9
  text: |-
    ### implement — changed
    - evidence: Sources/FoundationModelsMultitool/Capabilities/MCP/StdioServerProcess.swift (StdioServerTransport closes its two host fds one time, at its first `disconnect()` or `dispose()`, only when no `connect`/`send` into the inner transport is in flight; `connect()` and `send(_:)` after a teardown throw `MCPError.transportError(ENOTCONN)`); Tests/FoundationModelsMultitoolTests/StdioServerProcessTests.swift (3 new tests: disconnectClosesBothHostDescriptorsOfTheSpawn, disposeClosesBothHostDescriptorsOfANeverConnectedSpawn, connectAfterDisconnectThrows; each examines fstat identity or EBADF, with no time wait). RED: 3 failed. GREEN: 3 passed. Filtered `swift test --filter "StdioServerProcessTests|StdioCrashReapTests|MCPHandshakeDropTests|TransportFactoryTests|ToolModeMCPTests"`: 48 tests in 5 suites passed. Full `swift test`: 3423 tests in 292 suites passed, 0 issues. ShellRunner checked: no leak (see the research comment). The spawn error paths already closed each fd one time.
    - open: a transport that a host releases with no teardown keeps its fds. MCPServer always calls one teardown. Follow-up card ^es15fy5.
    - next: /review
  timestamp: 2026-12-06T13:42:47.349617+00:00
- actor: claude-code
  id: 01m95t0p4j1dcsb9f31741emhw
  text: |-
    ### review — clean
    - evidence: `review sha HEAD~1..HEAD` (e2869995). 2 files reviewed (StdioServerProcess.swift, StdioServerProcessTests.swift). counts: findings 0, confirmed 0, refuted 1, attempted 7, failed 0. No prior Review Findings sections. The test suite was not run in this step.
    - next: done. Follow-up card ^es15fy5 stays open.
  timestamp: 2026-12-06T13:52:09.362799+00:00
- actor: claude-code
  id: 01m95t1dzesrgahyvsvcr1ts43
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — StdioServerProcess.swift, StdioServerProcessTests.swift
    - test: green — swift test in the implement step, 3423 tests in 292 suites passed (no second run on the same tree)
    - commit: e2869995
    - review: clean — 0 findings; task in done
  timestamp: 2026-12-06T13:52:33.774610+00:00
position_column: done
position_ordinal: ffffffffb180
title: StdioServerProcess leaks the two host pipe fds of each spawn
---
Found during ^40hf1bp. `StdioServerProcess.spawn` makes the host ends of two pipes: the write end of the stdin pipe of the child (`requestDescriptor`) and the read end of its stdout pipe (`responseDescriptor`). Nothing closes them. `StdioTransport.disconnect()` of the swift-sdk does not close its descriptors, and `StdioServerTransport.disconnect()`, `dispose()` and the teardown in `ProcessState` do not close them. Each spawn thus leaks 2 fds for the life of the host.

## What to do
- [x] Close both host descriptors once per transport, after the read loop of the inner `StdioTransport` can no longer read them. A close while that loop still reads lets the loop read a later fd that has the same number.
- [x] Add a test that shows the fds of one spawn are closed after `disconnect()` (for example `fcntl(fd, F_GETFD)` gives `EBADF`, or the fd now names a different file), with no time wait.
- [x] Run the StdioServerProcessTests filter once and one full `swift test` once.