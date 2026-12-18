---
depends_on:
- 01MA5RZYA339CMQ4YCRC49QS44
position_column: todo
position_ordinal: 8d80
title: 'No nil with meaning: snapshots and git (N38, N39, N41-N45)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

### Conflicts for the user to decide before the fix
- GraphQL nullable OUTPUT fields (N26, N38, N48, N57) are a published schema contract. The enum must still encode to `null`, or the user changes the schema.
- JSON Schema bounds (N50) follow JSON Schema, where a missing bound means unbounded.
- `@Generable` result types (N56): it is not yet checked whether they can hold an enum with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **N38.** Snapshot output `trigger`/`toolCallId`/`files`/`at`/`owner` (SnapshotsGraphSchema.swift:66-83; use :123).
  - `nil` means the baseline.
  - Enum: `SnapshotOrigin { case baseline; case taken(trigger:, toolCall:, files:, at:, owner:) }`.
  - The schema conflict applies.
- [ ] **N39.** `TakeSnapshot`/`RollbackSnapshot` `checkpoint` + `correction` (TakeSnapshot.swift:24, 32; RollbackSnapshot.swift:33, 42; SnapshotsVerbResult.swift:23; use SnapshotsContext.swift:49), and `label` (SnapshotsToolTakeOperation.swift:33; SnapshotsGraphCatalog.swift:90).
  - Enums: `SnapshotOutcome { case made(SnapshotRecord); case refused(String) }` and `Label { case none; case text(String) }`.
- [ ] **N41.** HEAD state:
  - `GitRepositoryState.Head` `branch`/`commit` (GitRepositoryState.swift:38, 41).
  - `GitStatusReader.branch` (:71), where `nil` means detached, unborn, OR unreadable.
  - `Branches` `current`/`main` (Branches.swift:52, 56, 101; use Changes.swift:364 `branch ?? ""`).
  - Enums: `HeadState { case unborn; case detached(commit:); case onBranch(name:, commit:); case unreadable }` and `MainBranch { case none; case named(String) }`.
- [ ] **N42.** `GitRepositoryState` file `size`/`modified` (:53, :57).
  - Enum: `DiskPresence { case absent; case present(size:, modified:) }`.
- [ ] **N43.** `GitGraphChanges` `location`/`state` (:94, :104; use :273, :373).
  - `state` `nil` means not read yet OR the read failed.
  - Enums: `WatchTarget { case noRepository; case repository(GitRepositoryLocation) }` and `ReadState { case notRead; case failed; case read(GitRepositoryState) }`.
- [ ] **N44.** Git line and stat data:
  - Blame `sha`/`author`/`date` (Blame.swift:114-123) → `BlameOrigin { case uncommitted; case commit(sha:, author:, date:) }`.
  - Commit file `additions`/`deletions` (Commit.swift:103, 108; LibGit2CommitDetail.swift:69, 73) → `LineStats { case binary; case text(additions:, deletions:) }`.
  - `LibGit2MergeTarget.distance` (:94, :215) → `Distance { case uncountable; case commits(Int) }`.
  - `LibGit2Log.total` (:65).
  - `Changes` `parentBranch`/`range`/`parent` (Changes.swift:93, 123, 140).
- [ ] **N45.** Git runtime specs:
  - `DiffFileSpec.ref` (Diff.swift:236) → `FileSide { case workTree; case ref(String) }`.
  - LibGit2 log `path`/`message` (LibGit2Log.swift:150, 154) → `Filter { case all; case matching(String) }`.
  - Semantic `beforeContent`/`afterContent`/`isStructuralChange`/`commitSHA`/`author` (SemanticChange.swift:56-76; SemanticFileChange.swift:46-52; SemanticDiffer.swift:124-127; EntityMatcher.swift:153-189) → `EntityChange { case added(after); case deleted(before); case modified(before, after, structural:) }` and `Attribution { case none; case commit(sha:, author:) }`.

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- [ ] The `SnapshotsContext.hostSession` and `ShellRunner.sessionID` closures.