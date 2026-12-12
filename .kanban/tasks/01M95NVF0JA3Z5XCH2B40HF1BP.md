---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m95qxjbk1atdmz5zn98ypw1t
  text: |-
    Research (read code only, no repeat of the full run).

    1. What the symptom tells. A probe package in the scratchpad (sigprobe) made one Swift Testing test raise a signal, one run per signal:
    - SIGKILL (9): `swift test` exit 1, no summary, NO error line.
    - SIGTERM (15): exit 1, no summary, NO error line.
    - SIGPIPE (13): exit 1, no summary, and stderr has "Process '...swiftpm-testing-helper ...' exited with unexpected signal code 13".
    - A Swift trap (fatalError, force unwrap, precondition) gives SIGTRAP: SwiftPM prints the same "unexpected signal code" line, and macOS writes a crash report.
    Thus "exit 1, no summary, no line" fits SIGKILL or SIGTERM (or SIGINT) to the test process, and not SIGPIPE or a crash.

    2. No report. ~/Library/Logs/DiagnosticReports and /Library/Logs/DiagnosticReports have no report for the Multitool test process between 06:20 and 06:39. The reports at 06:35 and 06:39 are from other repositories (TodoListFeatureTests, EditorTextTests and others: exit tests). Those reports show that test runs of other repositories ran on the machine at the same time. There is no JetsamEvent report and no CODESIGNING kill, thus memory pressure and a changed binary are not shown. The system log has no record of the end of the test process. The log of the failed run was overwritten (scratchpad test.log is now a passed run).

    3. Every SIGKILL sender in this package, ruled out:
    - StdioServerProcess killAndReap: killpg(pid) and waitpid(pid) on a pid from posix_spawn (always > 0) that leads its own group (POSIX_SPAWN_SETPGROUP). ProcessState.take gives each pid to one teardown only, and the kill comes before the reap. It cannot reach the test process or its group.
    - StdioServerProcessTests kill-child test: kill(pid, SIGKILL) on the unreaped child; waitid(P_PID, WEXITED|WNOWAIT) does not reap. The write after the death goes to the stdin pipe, which has F_SETNOSIGPIPE (XNU raises SIGPIPE in dofilewrite only when FG_NOSIGPIPE is clear; F_SETFL O_NONBLOCK does not clear it).
    - ShellRunner ProcessGroupKill: killpg on the Subprocess child before its reap. ShellStateTests register getpid() as a group, but with a no-op signal closure; the ledger record of that group has the live test process as owner, thus reapLeftovers skips it.
    - ProcessLedger.killGroup: kills only when pid AND start time match a record child, and only when the record owner is not alive.
    - OwnedChild, ProcessLedgerTests, ShellCrashReapTests: each kill goes to an own unreaped child.
    - ProcessRegistry sweep: atexit only; no test calls sweep().
    - FoundationModelsCodeContext ProcessGroupChild (kill(-groupID)): not used by any Multitool source or test.
    - No kill(0), killpg(0), kill(-1) or exit() in the test process. GitNoProgramProbe calls exit() in its own executable.

    4. SIGPIPE paths, ruled out for this symptom (SIGPIPE would print a line): the loopback HTTP server uses a URLProtocol and no socket; there is no socket server in Sources or Tests; every Subprocess.run uses input: .none; ShellCommandGate sets F_SETNOSIGPIPE. Note: swift-subprocess 1.0.0-beta.1 on macOS (SUBPROCESS_ASYNCIO_KQUEUE) writes child stdin with a raw write() and no F_SETNOSIGPIPE, and commit 57ab9956 removed the process-wide SIG_IGN. No code here writes child stdin through Subprocess today, so it is not a cause now.

    5. Other findings (not the cause):
    - StdioServerProcess never closes the two host pipe fds (requestDescriptor, responseDescriptor). StdioTransport.disconnect does not close them. Each spawn leaks 2 fds. New card.
    - ShellCommandGateTests.withChild: `if child.isRunning { kill(child.processIdentifier, SIGKILL) }` can race with the reap of Foundation.Process and send SIGKILL to a reused pid, thus to an unrelated process on the machine. New card.
    - LoopbackURLProtocol calls its URLProtocolClient from a task on the cooperative pool, not from the thread of startLoading, and can call it after stopLoading. That is outside the URLProtocol contract. A failure there would be a crash (SIGSEGV), which prints a line and writes a report, thus it does not fit this symptom.

    Conclusion: no code path in this repository can send SIGKILL or SIGTERM to the test process. The most likely source is outside this process (for example a stale-pid kill from a test run of another repository that ran at the same time, like the race in item 5). That cannot be shown from the code here. No fix was made, by the rule "do not guess a fix".
  timestamp: 2026-12-06T13:15:30.035871+00:00
- actor: claude-code
  id: 01m95qyt9zzjy6zqwj1ecat42h
  text: |-
    ### implement — stuck
    - evidence: no cause found in the code of this repository. The symptom (exit 1, no summary, no "unexpected signal code" line, no crash report) fits SIGKILL or SIGTERM to the test process; the scratchpad sigprobe package showed this mapping (SIGKILL and SIGTERM print no line; SIGPIPE prints one). Every kill site in Sources and Tests targets an own unreaped child or its group, and none can reach the test process (see the research comment). No file changed. No swift test run of this package, because there was no code change to test.
    - new cards: 01M95QYAH294B2W2VD8BBTEAFX (StdioServerProcess leaks two pipe fds per spawn), 01M95QYFFG0WNF43SSRSG5C7FW (ShellCommandGateTests withChild can SIGKILL a reused pid).
    - next: a person decides. Options: (1) keep the card open and catch the next failure with stderr saved and a list of the swift test runs of other repositories that run at the same time; (2) fix the stale-pid kill races in this and sibling repositories (card 01M95QYFFG0WNF43SSRSG5C7FW is one), because a stale-pid SIGKILL from another process is the one source that fits the symptom; (3) close the card.
  timestamp: 2026-12-06T13:16:10.943634+00:00
- actor: claude-code
  id: 01m95qzqf75pnz4yj3gnvmce78
  text: |-
    ### finish iteration 1 — stuck
    - implement: stuck — the cause is not in the code of this repository. The symptom matches a SIGKILL or SIGTERM to the test process. Every kill site was examined and ruled out.
    - test: not run (no code change)
    - commit: none
    - review: not run
    - next: fix the stale-pid kill race in card ^sg5c7fw (ShellCommandGateTests.withChild) and the fd leak in card ^bbteafx. A person decides if this card stays open.
  timestamp: 2026-12-06T13:16:40.807072+00:00
- actor: wballard
  id: 01m9fvqkhefxrtsnatpe7rh2vq
  text: 'QUESTION FOR THE USER: no cause is in this repository (research comment of 2026-12-06), and the stale-pid kill race ^sg5c7fw is fixed on main at c922e2d2. Do we keep this card open to catch the next full run that ends with exit 1 and no summary (stderr kept), or close it?'
  timestamp: 2026-12-10T11:34:33.262159+00:00
- actor: wballard
  id: 01m9fxqzyjypcwnf411b3tf6km
  text: 'CLOSED (coordinator, with the user''s rule): no cause in this repository; the stale-pid race is fixed (c922e2d2). A new case gets a new card with its kept stderr.'
  timestamp: 2026-12-10T12:09:43.122163+00:00
position_column: done
position_ordinal: ffffffffffb280
title: Full swift test run ended with exit 1 and no summary
---
During /finish of ^3m46tyv (2026-12-06), one full `swift test` run ended with exit 1. It gave no Swift Testing summary. Its log showed no failed test, no issue and no warning in package code. A second full run with the same code passed (3414 tests in 291 suites).

The tests in flight at the end of the failed run:
- `StdioServerProcessTests` `killingTheChildExternallySurfacesAsAThrownErrorAndNotASignal`
- the loopback `tools/list` test
- the loopback echo test

Each of these suites passes when it runs alone.

## What to do
- [ ] Find the cause of the exit with no summary. Start with the stdio child-kill test. A signal or a child-process kill can stop the test process.
- [ ] Fix the cause in the test or in the code. The fix must not depend on machine speed. Do not add a load rule. Do not repeat the run many times to find the failure.
- [ ] Do one full `swift test` run, and make sure that it ends with a summary.