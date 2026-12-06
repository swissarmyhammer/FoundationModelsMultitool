---
assignees:
- claude-code
position_column: todo
position_ordinal: '80'
title: StdioServerProcess leaks the two host pipe fds of each spawn
---
Found during ^40hf1bp. `StdioServerProcess.spawn` makes the host ends of two pipes: the write end of the stdin pipe of the child (`requestDescriptor`) and the read end of its stdout pipe (`responseDescriptor`). Nothing closes them. `StdioTransport.disconnect()` of the swift-sdk does not close its descriptors, and `StdioServerTransport.disconnect()`, `dispose()` and the teardown in `ProcessState` do not close them. Each spawn thus leaks 2 fds for the life of the host.

## What to do
- [ ] Close both host descriptors once per transport, after the read loop of the inner `StdioTransport` can no longer read them. A close while that loop still reads lets the loop read a later fd that has the same number.
- [ ] Add a test that shows the fds of one spawn are closed after `disconnect()` (for example `fcntl(fd, F_GETFD)` gives `EBADF`, or the fd now names a different file), with no time wait.
- [ ] Run the StdioServerProcessTests filter once and one full `swift test` once.