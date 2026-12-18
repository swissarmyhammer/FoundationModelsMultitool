---
depends_on:
- 01MA5RZVV8GXG5AQVPP1WKNDWV
position_column: todo
position_ordinal: 8b80
title: 'No nil with meaning: shell (N29-N33)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

## Items (from ^4zxajyy, verbatim)

- [ ] **N29.** `CommandRecord` (Shell/ShellState.swift:67-92).
  - `exitCode` `nil` = still running (and `-1` = timed out). `completedAt`/`completedAtWall` duplicate `status`. `owner` `nil` = no session. `holdingRunToken` `nil` = none. `reportReadFailure`. Use: Execute.swift:646.
  - Fix: move the end facts into `CommandStatus { case running; case exited(code:, at:, wall:); case timedOut(at:, wall:) }`, and add `CommandOwner { case unowned; case session(String) }`, `RunHolder`, and `ReadHealth` (N13).
- [ ] **N30.** `ShellRunner.Request.workingDirectory`/`timeout` (ShellRunner.swift:231, 238), passed through from `@Generable` (Execute.swift:355-369).
  - Use: ShellRunner.swift:694.
  - Enums: `WorkingDirectory { case runnerDefault; case path(String) }` and `TimeLimit { case unlimited; case after(Duration) }`.
  - Resolve in `Execute.call` (:364).
- [ ] **N31.** Runner fields:
  - `defaultWorkingDirectory` (:172, `nil` = the current directory of the process; use :567).
  - `outputChunkStream`/`callerOutputChunkStream` (:133, :150).
  - The `sessionID` closure (:183; ShellCapability.swift:147).
  - Enums: `DefaultDirectory { case processCurrent; case path(String) }` and `OutputTee { case none; case stream(ShellOutputChunkStream) }`.
  - Resolve in `ShellCapability`.
- [ ] **N32.** Shell results and output:
  - `sessionID`/`incompleteOutput`/`unreadCommands`/`note` (GrepHistory.swift:85, 110, 114; GetLines.swift:79, 95, 100).
  - `ShellCommandOutput.loss` (:254) and the state `handles`/`failure` (:512, :518).
  - `outputLoss` (OutputChunkStream.swift:225, 280; use Execute.swift:652).
  - Enums: `OutputCompleteness { case complete; case lost(ShellOutputLoss) }` and `OutputFiles { case open(Handles); case ended; case failed(Failure) }`.
- [ ] **N33.** The shell store page `after: PageCursor?` (ShellState.swift:869).
  - Enum: `PageStart`.

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- [ ] `ShellState.startCommand(owner: = nil, holdingRunToken: = nil)`.
- [ ] The `SnapshotsContext.hostSession` and `ShellRunner.sessionID` closures.