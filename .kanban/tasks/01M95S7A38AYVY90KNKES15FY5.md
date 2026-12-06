---
assignees:
- claude-code
position_column: todo
position_ordinal: '80'
title: StdioServerTransport released with no teardown keeps its two host fds
---
Found during ^bbteafx. The vended `StdioServerTransport` now closes its two host pipe fds at its first `disconnect()` or `dispose()`. A host that releases the transport with neither call (for example after only `StdioServerProcess.shutdown()`, as several tests of `StdioServerProcessTests` do) keeps the two fds for the life of the host. `MCPServer` always calls one of the two, thus the production path does not leak.

## What to do
- [ ] Close the two fds in the `deinit` of `StdioServerTransport` when no teardown closed them. The read loop of the inner `StdioTransport` can still run at that time, thus the close must come after `inner.disconnect()` returned. `deinit` cannot `await`: find a form that does not leak an unstructured task, and that a test can observe with no time wait.
- [ ] Add a test that shows the fds are closed after the last release of a transport that had no teardown.
- [ ] Run the StdioServerProcessTests filter once and one full `swift test` once.