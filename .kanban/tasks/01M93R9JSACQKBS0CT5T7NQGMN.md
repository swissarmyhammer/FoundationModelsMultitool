---
comments:
- actor: wballard
  id: 01m93rvmmwppy1q4n6pshzawbw
  text: |-
    Research + implementation notes:
    - The local Package.resolved (untracked) pinned Extras ec528ec, which lacks ExternalSessionHost, so HEAD did not build; ran swift package update first (pins only, not committed).
    - Red: 4 tests failed for the expected reason (HardeningTests default nil, MultiToolExecutionTests default top-level timeout nil, MCPServerCallTests public-init callTimeout nil, bare call on ManualClock with no bound answers the tool result and records no sleep).
    - runCode: executionTimeLimit is TimeInterval? (default nil, host value clamped max(0,_)); defaultExecutionTimeLimit removed. timeout(from:) returns it unchanged for depth 0.
    - MCP: callTimeout is Duration? (default nil); defaultCallTimeout/defaultCallTimeoutSeconds removed; startBareTimeout guards nil and starts no timer; the timeout message now takes the bound the timer slept for (static timedOutReason(after:)).
    - Docs updated: MultiToolConfiguration, MultiTool+Background (mount + timeout), RunCodeArguments note, Execute heartbeat note, SearchToolsTool history note, MCPServer, MCPServer+Call header/call/timer, MCPTool, docs/SECURITY.md.
    - Test support: MCPTestSupport and MCPServerCallTests helper defaults callTimeout to nil, mirroring MCPServer; bounded tests already pass explicit values (bareCallTimeout 50 ms, RunCodeToolTimeoutTests windows).
    - BackoffPolicy.connectTimeout untouched.
  timestamp: 2026-12-05T18:53:26.556644+00:00
- actor: wballard
  id: 01m93v91cj9fk54r7qepccmrqd
  text: |-
    Found during the full run: 4 tests (HostAndEmitter, SuspendedContext alive-window, two BackgroundSettleGrace execute-mail tests) waited for 2 sleepers on the ManualRunClock (default run timeout + settle period) and hung forever once the default had no run timeout. Fixed: the settle-period tests now use the shared settlePeriodTimers (1); the alive-window test sets an explicit host executionTimeLimit (1 s > the 0.6 s alive window) so its timer wait keeps its meaning.

    ### implement — changed
    - evidence: swift build --build-tests clean (no warnings); swift test --skip-build: 3375 tests in 288 suites passed, 0 failures. Files: MultiToolConfiguration.swift, MultiTool+Background.swift, MultiTool.swift, Shell/Execute.swift, Discovery/SearchToolsTool.swift, MCP/MCPServer.swift, MCP/MCPServer+Call.swift, MCP/MCPTool.swift, docs/SECURITY.md; tests HardeningTests, MultiToolExecutionTests, MCPServerCallTests, Support/MCPTestSupport, SuspendedContextTests, HostAndEmitterTests, BackgroundSettleGraceTests.
    - next: commit + push, downstream ACPAgent build check, then /review
  timestamp: 2026-12-05T19:35:42.738986+00:00
- actor: wballard
  id: 01m93vgbex781p2ffqt1cz13w3
  text: |-
    ### commit — changed
    - evidence: cdebdcc9 feat: background tools have no timeout unless the host sets one (rebased onto ffef668a; rebased tree: 3408 tests in 291 suites passed, no warnings; pushed to main)
    - downstream: FoundationModelsACPAgent swift package update foundationmodelsmultitool -> cdebdcc, swift build: Build complete, no errors. Its Package.resolved is gitignored, nothing committed there. FoundationModelsRouter does not depend on Multitool, and no Router or ACPAgent source uses executionTimeLimit, defaultExecutionTimeLimit, callTimeout or defaultCallTimeout.
    - next: /review
  timestamp: 2026-12-05T19:39:42.429646+00:00
- actor: claude-code
  id: 01m95pgzh39revnqcq636z9659
  text: |-
    ### test — green
    - evidence: swift test, one run, exit 0. Test run with 3417 tests in 291 suites passed. 0 failed, 0 skipped. One build-system warning: "missing creator for mutated node" for the mlx-swift_Cmlx bundle. It comes from a dependency, not from package code. I changed no files.
    - next: review
  timestamp: 2026-12-06T12:51:08.963030+00:00
- actor: claude-code
  id: 01m95pmc40swzz5c3hy0vh4vrt
  text: |-
    ### review — clean
    - evidence: review sha cdebdcc9~1..cdebdcc9. 0 findings, 0 confirmed, 0 refuted. 14 validator runs attempted, 0 failed. 15 files reviewed. The review did not examine docs/SECURITY.md, because no validator matches that file. The .kanban files are excluded by .reviewignore. The task has no prior Review Findings sections.
    - next: none. The task moved to done.
  timestamp: 2026-12-06T12:53:00.160096+00:00
- actor: claude-code
  id: 01m95pmt8e9rs1q3na4y4bbzx5
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — earlier session, committed and pushed at cdebdcc9
    - test: green — swift test, 3417 tests in 291 suites passed
    - commit: cdebdcc9 (no new commit; work already committed)
    - review: clean — 0 findings; task in done
  timestamp: 2026-12-06T12:53:14.638260+00:00
position_column: done
position_ordinal: ffffffffaf80
title: 'Background tools: no timeout unless requested (runCode executionTimeLimit, MCP callTimeout)'
---
User decision: background tools have no timeout unless one is requested. Shell `execute` already works this way (optional `timeout`, absent = no limit; the caller cancels). Make `runCode` and MCP bare calls match.

## runCode
- [x] `MultiToolConfiguration.executionTimeLimit` becomes `TimeInterval?`, default `nil` (no limit). A host value is still clamped `max(0, …)`.
- [x] `MultiTool+Background` `timeout(from:)` returns it (nil = no tool timeout) for depth-0 runs.
- [x] Remove `defaultExecutionTimeLimit = 120`; update doc comments (no clock unless the host sets one; the caller cancels).
- [x] Do NOT add a timeout to `RunCodeArguments` (schema carries no clock).

## MCP
- [x] `MCPServer.callTimeout` becomes `Duration?`, default `nil`; when nil no bare timer starts (`startBareTimeout(for:)`).
- [x] Bounded behaviour unchanged when a value is given.
- [x] Fix the timeout message that interpolates `callTimeout`.
- [x] Update doc comments (incl. the note in MCPServer+Call.swift).
- [x] Leave `BackoffPolicy.connectTimeout` (10 s) alone.

## Tests (TDD)
- [x] Red first: default config has no executionTimeLimit and top-level `timeout(from:)` answers nil; default MCPServer bare call outliving 120 s on the test clock does not time out.
- [x] Update tests asserting 120 (HardeningTests, RunCodeToolTimeoutTests, MCPServerCallTests, MCPTestSupport); bounded tests pass explicit values.
- [x] Full suite green, no new warnings; commit + push main.
- [x] Check downstream builds (ACPAgent after `swift package update foundationmodelsmultitool`; do not commit its Package.resolved).