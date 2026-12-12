---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9k6pdmndn0f5g9qpxbhzzqm
  text: |-
    ### implement — changed (partial: the cause is measured, the residual load is not removed)
    Measured: the 3 tests alone take 0.07 s (3 SessionsGraphShareTests cases 0.3 s in total). Nothing waits on a clock, lease or poll. They are queued: every one of 5766 tests starts at once, the time limit counts the queue. Whole run 202 s (m5u1) in the baseline; serial run 696 s; avg 8.5 busy cores of 30 in the parallel run.
    Cause found 1 (fixed): the real FSEvents stream of `.testProcessWatcher` that each files capability of a test started: EditContentReadRuleTests alone 89 s -> 9.7 s with `.none`; whole run 202 s -> 118/133/147 s. Commit gives `.none` in 51 unit test files (66 sites); the integration package keeps the real watch.
    Cause found 2 (NOT fixed, production code): composing a `ComposedGraphQLEndpoint` (MultiTool.GraphQLSurface, 33 ms) and building an OperationTool/SessionsTool do not scale with threads: 30 concurrent GraphQLSurface builds took 3.7 s (ideal 0.04 s), 100 concurrent SessionsTool inits 1.16 s. Thousands of tests build a MultiTool, so they serialize behind this. A fix would be in the composition (a global lock or runtime metadata contention), not in the tests.
    Not changed: a stub router with a fake FSEvents service (no gain: 120 s vs 118 s).
    FilesGraphTreePageTests / FilesGraphChangesTests: same cause (queue behind the whole run, 8.5 s and 1.8 s of own work serial); FilesGraphChangesTests already uses a fake FSEvents service.
    Final full run: 5766 tests in 439 suites passed, 147 s, SessionsGraphShareTests tests 19-66 s (before: 180-196 s on the same Mac).
  timestamp: 2026-12-11T18:43:52.085484+00:00
position_column: done
position_ordinal: ffffffffffef80
title: 'CI red: SessionsGraphShareTests hit the 60 s time limit on the CI runner'
---
CI run 48785993482 (main 33af7a70) and the earlier run 48713907404 fail with "Time limit was exceeded: 60.000 seconds" at SessionsGraphShareTests.swift:310 (both cases, NOT_SHARED) and :426 (add share gives one changed entry). The other 5697 tests pass. On the remote Mac the suite passes but takes about 30 s, so find what waits (a real clock, queueing behind other suites, or a feed that waits) and remove the wait. Do not raise the limit without a measured reason. Other CI runs also show 60 s limits in FilesGraphTreePageTests and FilesGraphChangesTests (run 48705794540): check if the cause is the same.

- [ ] The cause is named with a measurement.
- [ ] CI Build & test is green on main.

#ci