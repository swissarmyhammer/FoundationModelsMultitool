---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m95rcz4c0ze5f734z5rkq3vw
  text: |-
    Implementation notes.
    - `OwnedChild` (Tests/.../Support/OwnedChild.swift) now takes `program` and `arguments` (the default stays `/bin/cat`). It has `send(_:)`, which sends a signal only before `finish()` reaped the child, and `closeInput()`, which closes the standard input with no wait. `finish()` is the only `waitpid`. Thus a signal of this type cannot reach a reused pid.
    - `ShellCommandGateTests.withChild` spawns an `OwnedChild`. At the end of `body`, on a return and on a throw, a `defer` sends SIGKILL and then reaps the child. A child that exited already is a zombie until that reap, and the signal does nothing to it. `Process`, `Pipe`, `terminate()` and `ProcessExitWait.waitUntilGone` are gone from the suite. Each of the five tests keeps its checks.
    - New suite `OwnedChildTests`: the child runs the named program; a signal before the reap reaches the child; a signal after the reap is not sent.
    - Discovery: a child of `posix_spawn` gets the ignored SIGTERM of the test process, thus SIGTERM did not end a `cat` child (it exited 0). The tests use SIGKILL, which no process can ignore. `Process.terminate()` (SIGTERM) on a spawned child is thus not a sure stop in this target.
    - Scan of the test target for the same check-then-kill pattern: `StdioServerProcessTests` sends `kill(pid, SIGKILL)` to a child that the product reaps only in its teardown (`killpg` then `waitpid`), after the kill. The pid cannot be reused before that kill, thus no change. `killpg`/`kill` with signal 0 in `ShellSessionSweepTests`, `ProcessLiveness` and `TestRunFolder` are probes that do nothing to a process. No other match.
  timestamp: 2026-12-06T13:23:54.636091+00:00
- actor: claude-code
  id: 01m95rd4mqsdmxbw8jqba0weft
  text: |-
    ### implement — changed
    - evidence: 3 files — Tests/FoundationModelsMultitoolTests/Support/OwnedChild.swift, Tests/FoundationModelsMultitoolTests/ShellCommandGateTests.swift, Tests/FoundationModelsMultitoolTests/OwnedChildTests.swift (new). `swift test --filter "OwnedChildTests|ShellCommandGateTests|ShellCrashReapTests|ProcessLedgerTests|StdioCrashReapTests"`: 26 tests in 5 suites passed. Full `swift test`: 3420 tests in 292 suites passed, exit 0, no warnings.
    - next: review
  timestamp: 2026-12-06T13:24:00.279305+00:00
- actor: claude-code
  id: 01m95rfyy1hh2x8k0723knjjp5
  text: |-
    ### review — clean
    - evidence: `review sha HEAD~1..HEAD` (c922e2d2). 3 files reviewed, 7 validator runs attempted, 0 failed. 0 findings, 0 confirmed, 0 refuted. The task has no earlier review findings and no unchecked items.
    - next: none. The task is in done.
  timestamp: 2026-12-06T13:25:32.737959+00:00
- actor: claude-code
  id: 01m95rgbeftexjv8mfmqcw86rf
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — OwnedChild.swift, ShellCommandGateTests.swift, OwnedChildTests.swift (new)
    - test: green — swift test in the implement step, 3420 tests in 292 suites passed (no second run on the same tree)
    - commit: c922e2d2
    - review: clean — 0 findings; task in done
  timestamp: 2026-12-06T13:25:45.551461+00:00
position_column: done
position_ordinal: ffffffffb080
title: ShellCommandGateTests withChild can SIGKILL a reused pid
---
Found during ^40hf1bp. On the throw path, `ShellCommandGateTests.withChild` does `if child.isRunning { kill(child.processIdentifier, SIGKILL) }`. `Foundation.Process` reaps the child on its own. Between `isRunning` and `kill` the child can exit and be reaped. The kernel can then give the pid to an unrelated process, such as a test process of another repository that runs at the same time, and the test sends SIGKILL to that process. A test process that gets SIGKILL ends with exit 1, no summary and no error line.

## What to do
- [x] Remove the race. Spawn the child with a type that this process reaps itself (for example `OwnedChild`, which kills before its own `waitpid`), or another way that sends no signal after a reap is possible.
- [x] Keep each existing test of the suite, with the same checks.
- [x] Run the ShellCommandGateTests filter once and one full `swift test` once.