---
comments:
- actor: wballard
  id: 01m9gjbpm1pzhxfvyqf9gckw1d
  text: 'Done on main 93c440b4 (full run 5405 on 10b63d8c; the commit after it is comments only; review found no code problem). The flake was a REAL race: DropObservingTransport.connect() and the close''s disconnect() both called StdioServerTransport.disconnect(); only one took the pid in ProcessState.terminateIfCurrent, the other returned before waitpid ended; shutdown() had the same gap. Each teardown path now goes through tearDown(taking:), keyed by a teardown id, and returns only after every teardown in flight ended. The flaky test now checks didReap came by the end of the connect (no wait).'
  timestamp: 2026-12-10T18:10:00.449178+00:00
position_column: done
position_ordinal: ffffffffffc280
title: 'StdioServerProcessTests: a child was not reaped in a full run (a flaky test is a bad test)'
---
From the step 5 lane's full run on 0509e412: StdioServerProcessTests had 1 issue (a child process was not reaped); it passed in the next filtered run. A flaky test is a bad test: find the wait that is not a gate (reap by event), and make it deterministic. Log: scratchpad s5 full log. #mcp #tests #bug