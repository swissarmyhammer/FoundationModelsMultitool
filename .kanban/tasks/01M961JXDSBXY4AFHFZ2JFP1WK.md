---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m961knp2v1h5f1xw9y09a3ny
  text: 'Sibling check (2026-12-06): ACPAgent origin/main names MCPServerError only in a doc comment (Sources/FoundationModelsACPAgent/Tools/MCPComposition.swift:826). It has no switch, case or catch on its cases. A change of a public MCPServerError case does not break the ACPAgent build. When this card is on Multitool main, send the sha to the ACPAgent peer (foundationmodelsacpagent-84).'
  timestamp: 2026-12-06T16:04:51.522022+00:00
- actor: claude-code
  id: 01m962wswe8ctgpvcmaa0rfjek
  text: 'Pause: the coordinator stopped new builds. Nothing is tested and nothing is committed. The tests are in the worktree agent-a6c31097395762f71, with the new `stdioError` value of the two MCPServerError cases set to nil (RED state). The production patch is ready but not applied: /private/tmp/claude-501/s/081243763839/scratchpad/green.py. The descriptor test is an exit test, thus the raised limit and the filled descriptors stay in a process of their own. No sibling repo under swissarmyhammer names `backoffExhausted` or `connectConfigurationFailed` in its Swift sources.'
  timestamp: 2026-12-06T16:27:19.310667+00:00
- actor: claude-code
  id: 01m9689q5bwzstx2kq264vy4rr
  text: |-
    ### implement — changed
    - evidence: commit 89d2ff1e on branch worktree-agent-a6c31097395762f71 (one commit on main e9ddc866), 7 files: BackoffPolicy.swift, MCPServer+Connection.swift, StdioServerProcess.swift, TransportContracts.swift, ResilienceTests.swift, StdioServerProcessTests.swift, TransportFactoryTests.swift. RED: 40 tests, 9 issues; without the fix, respawn threw nothing and a child started. GREEN: 40 of 40. Full swift test: exit 0, 3483 tests in 295 suites passed.
    - scope added by the coordinator: the results of the posix_spawnattr calls are checked in the same way. No test makes one of these calls fail, because a test cannot force that failure.
    - descriptor test: it opens /dev/null until each number below OPEN_MAX is in use, and then calls the real respawn. It is an exit test, thus the limit change stays in a process of its own.
    - next: merge the branch and run the review. Then send the sha on main to the ACPAgent peer.
  timestamp: 2026-12-06T18:01:45.387627+00:00
- actor: claude-code
  id: 01m968ezpabrp41nfghn0w45k7
  text: |-
    ### review — clean
    - evidence: review sha 89d2ff1e~1..89d2ff1e — 0 findings, 0 confirmed, 1 refuted, 7 of 7 files reviewed, 0 failed, 0 skipped. There is no earlier finding.
    - comparison with the card: each work item is in the commit. `spawnChild` closes no pipe descriptor, and `spawn` closes the four descriptors one time when it throws. The code uses the returned error number, not `errno`. EBADF, EMFILE and ENFILE are retryable; each other errno of `spawnFailed` is not. The descriptor test is an exit test in its own process and uses no time limit. A C probe on this machine: for descriptor 10240, adddup2 and addclose return 9 (EBADF) and leave `errno` at 0.
    - not run: swift build and swift test, as the coordinator told me. The test evidence is in the implement record.
    - next: merge the branch worktree-agent-a6c31097395762f71 into main. Then send the sha on main to the ACPAgent peer.
  timestamp: 2026-12-06T18:04:37.962856+00:00
- actor: claude-code
  id: 01m968fn9g7maty61ypr6ehxw9
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — 7 files
    - test: green — swift test, 3483 tests in 295 suites passed
    - commit: 89d2ff1e (branch worktree-agent-a6c31097395762f71, not merged into main yet)
    - review: clean
  timestamp: 2026-12-06T18:05:00.080808+00:00
position_column: done
position_ordinal: ffffffffb480
title: A stdio spawn must fail when a posix_spawn file action fails
---
Source: fault report from the ACPAgent peer (ACPAgent card ^s2y8y83).

## Fault
On macOS, a posix_spawn file action refuses a descriptor number that is 10240 (OPEN_MAX) or more, and gives EBADF. `StdioServerProcess.spawnChild` (Sources/FoundationModelsMultitool/Capabilities/MCP/StdioServerProcess.swift, about line 531 and line 538) does not check the results of `posix_spawn_file_actions_adddup2` and `posix_spawn_file_actions_addclose`. Then posix_spawn still gives 0, and the child starts with the stdin and stdout of the PARENT. In `acp-agent acp`, those are the ACP wire. The child writes onto the wire of the agent, and the connect times out. A small C probe shows the fault: descriptor 10300 gives EBADF.

Also:
- The NonRetryableConnectError conformance (StdioServerProcess.swift, about line 620) makes `spawnFailed` non-retryable for every errno. But EBADF and EMFILE come from too many open files in the parent, not from a bad command. These errors can be transient.
- `MCPServerError.backoffExhausted` and `connectConfigurationFailed` (BackoffPolicy.swift, about line 134 and line 146) keep the cause only as a string. A host cannot identify a spawn failure.

ACPAgent now limits its own soft descriptor limit to 10240 at start (ACPAgent e2ce750d). An app that embeds this library without that limit still has the fault.

## Work
- [x] Check the result of `posix_spawn_file_actions_init`, of each `adddup2`, of `addopen` and of each `addclose`. When a result is not 0, throw `spawnFailed(command:errno:)` with that errno, and do not call posix_spawn. Close all pipe descriptors exactly once on this path.
- [x] Make `spawnFailed` with EBADF, EMFILE or ENFILE retryable, the same as `pipeCreationFailed`. Keep `spawnFailed` with other errno values (ENOENT, EACCES, ENOEXEC) non-retryable.
- [x] Let a host identify a spawn failure without parsing a string. Possible solution: keep the underlying error as a typed value (for example a `StdioServerProcessError`) next to the string, or add an errno field. Do not break the public API of ACPAgent: check its use of `MCPServerError` before you change a case.
- [x] Tests: a spawn whose childStdin descriptor is 10240 or more (dup a pipe end to a high number with fcntl F_DUPFD after you raise the soft limit, or skip when the hard limit is too low) throws `spawnFailed` with EBADF and does not start a child. A unit test for the retry class of each errno. No test may depend on machine speed.

## Acceptance
- A file action that fails gives a thrown error, never a child that has the parent's stdio.
- `swift test` is green.