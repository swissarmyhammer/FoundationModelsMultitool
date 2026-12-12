---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9e77ydzrgyhg5s9r4a08dc5
  text: Done on main 61a6a4bf (Extras 3ab2b23; full run 5035 tests; review PASS). The shell lease holds the liveness hold from before the spawn to each end path; the 30 s heartbeat is gone.
  timestamp: 2026-12-09T20:17:14.175115+00:00
position_column: done
position_ordinal: ffffffffff9680
title: The shell lease holds the ToolContext liveness hold; the 30 s heartbeat goes
---
Q9 (1), a decision of the coordinator (card ^hv04ce2). Extras main c2f5e74 adds `context.beginLivenessHold()` / `hold.end()` and `withLivenessHold { }`. While a hold is open, the no-progress timeout does not fire.
- [ ] Pin Extras c2f5e74.
- [ ] The shell lease opens a hold when its process starts and ends it when the process ends (every path: exit, kill, cancel, error).
- [ ] The 30 s heartbeat and its number go.
- [ ] Tests: a silent command that runs past the no-progress window is not timed out (driven by a test clock or gate, no wall clock); the hold ends at the process end on each path.
#shell #numbers