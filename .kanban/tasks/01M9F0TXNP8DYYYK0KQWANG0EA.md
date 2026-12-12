---
comments:
- actor: wballard
  id: 01m9fy5q6mz1195m844qr6r025
  text: 'Done on main 2f3c1583 (full run 5307 tests; review PASS; read by the lead). ShellExitGate: an atexit handler registered after swift-subprocess''s own (so it runs first) refuses each spawn after the exit starts and waits for admitted spawns; every descriptor path closes; ShellExitProbe race test (SIGSEGV before, refused after). Upstream issue text: scratchpad/sx-upstream-issue.md (not filed).'
  timestamp: 2026-12-10T12:17:12.916507+00:00
position_column: done
position_ordinal: ffffffffffb480
title: ShellRunner does no spawn once the process exits, and closes every descriptor (exit-time SIGSEGV in swift-subprocess)
---
From ACPAgent (its card 30w4z4s): full test runs sometimes end with SIGSEGV in the helper AFTER the last test passed, and once with _assertionFailure on the main thread. swift-subprocess (only our ShellRunner.swift imports it) registers atexit handlers at its first spawn: _shutdownWorkerThread (Thread.swift:219-239) joins the worker and FREES its queue mutex/cond, and enqueue (:155) has no guard after it, so a spawn or resolveExecutablePath (Configuration.swift:344) during exit locks freed memory. AsyncIO.shutdown (AsyncIO+KQueue.swift:246), _safelyClose (Configuration.swift:950, EBADF) and the IODescriptor deinit (:1035, 'was not closed') call fatalError.
- [ ] ShellRunner refuses new work once the process exits: an exiting state, set by an atexit handler that runs BEFORE Subprocess's teardown (atexit runs in reverse order of registration: register ours AFTER Subprocess registers, at or after the first spawn), checked before each spawn and each resolveExecutablePath; a refused spawn gives a clear error.
- [ ] Every descriptor ShellRunner opens is closed on each path (no IODescriptor dropped unclosed): read each path, and test the error paths.
- [ ] A test that reproduces the exit race in a helper process, if one is practical (a child process that spawns during exit), and shows no crash.
- [ ] Consider an upstream issue in swift-subprocess with the evidence. #shell #bug