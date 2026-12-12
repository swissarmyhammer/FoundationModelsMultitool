---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9cg52yg8jjzkktsg6dsa1bk
  text: 'Part fixed on main 10b7427c, from samples (not FolderWatch): each test''s time limit counts from the start of the run, and heavy tests (generic type lookups in a debug build) held the processors. The alias test went from 77 s to 5 s, and the byte counter from 12.7 s to 4.3 s. The full run passed 4658 tests with 0 time-outs, and the first test now ends at 36 s (it was 96 s). STILL OPEN: 481 tests take over 60 s. Next: Extras computes `operationDescriptors` one time per tool (the coordinator sent Extras that card). Then measure again, and only then a width setting with a named source. Shared note 36.'
  timestamp: 2026-12-09T04:14:28.816357+00:00
- actor: claude-code
  id: 01m9cgdzdfp00k4sh96jv00yk2
  text: 'Extras main 7d2b9ff: `OperationTool` builds `operationDescriptors` and its resolver tables ONE time, at init, and a fork shares them. Measured: 1000 reads went from 45 ms to 0.1 ms. The API is unchanged. Next: pin 7d2b9ff on main, then measure the full run again (the tests over 60 s, and the start of the first test end), and take a new sample.'
  timestamp: 2026-12-09T04:19:20.111186+00:00
- actor: claude-code
  id: 01m9cyjydqhw1bgefp7qqnkmgg
  text: 'Closed on evidence. With Extras 7d2b9ff (the descriptors are made one time per tool), the marks lane''s full run took 46.2 s for the WHOLE run, with 0 tests over 60 s. Later full runs on main took 46–61 s in all (4745–4818 tests), with no time-out: the full run used to start ending tests only after 61–132 s. The cause was named from samples (note 36 in NOTES-for-lanes.md): the work ahead of each test, not FolderWatch. No width setting was needed.'
  timestamp: 2026-12-09T08:26:42.999040+00:00
position_column: done
position_ordinal: ffffffffff8980
title: Tests that pass alone time out at 60 s in a full run (MCP Trash, share feed, second connect)
---
Found in Part A's full run on m3u1 (log pa-full.log): 10 tests hit "Time limit was exceeded: 60.000 seconds", with suites at about 141 s, and one gave INTERNAL in place of MCP_SERVER_EXISTS after its time-out. The same 3 suites alone pass, 64 tests in 0.3 s. SessionsGraphShareTests had the same time-outs in the golden lane's broad run earlier.
- MCPServersTrashTests:117, :311, :411, :486
- SessionsGraphShareTests:250, :489
- SecondConnectTests:121
Tests are deterministic (no clock), so a time-out under load means a test WAITS on something that the load starves or holds. For example: a shared process-wide watcher or actor; a task that waits for a FSEvents or a network event; a serial queue; `Task.detached` work that never gets its turn; or a heavy new test that takes the cooperative pool (the seeded 400-tree glob test, the FolderWatch batch tests).
- [ ] Find the wait of each test, with a trace or by reading the code.
- [ ] Fix the cause: a gate in place of a wait for a real event, no shared global state between tests, or a heavy test that yields.
- [ ] Show that the full run does not hit a time-out; for example, run the full suite with these suites duplicated in parallel load.
#tests #bug