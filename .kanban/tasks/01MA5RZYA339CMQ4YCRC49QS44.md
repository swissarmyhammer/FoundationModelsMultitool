---
depends_on:
- 01MA5RZX2RBYAM51G58E407CPF
position_column: todo
position_ordinal: 8c80
title: 'No nil with meaning: files (N34-N37)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

The scope is runtime structures only. Configuration types and raw `@Generable` input that is resolved at the boundary are left out. Each item: where it is, what `nil` means, the enum that replaces it, and where the value is resolved. There are 58 items, covering about 290 fields; sections N56-N58 are the bulk patterns. Line numbers are as of commit 4baf06a0.

## Items (from ^4zxajyy, verbatim)

- [ ] **N34.** `EditEngine` request `occurrence` + `replaceAll` (EditEngine.swift:94, 134; use :500).
  - Enum: `OccurrenceSelector { case unique; case all; case nth(Int) }`.
  - Resolve in `Edit.call` and the `editFile` mutation.
- [ ] **N35.** `PathGuard.workspaceRoot` (PathGuard.swift:97; use :337).
  - `nil` means no confinement.
  - Enum: `Confinement { case unconfined; case roots(primary: URL, additional: Set<URL>) }`.
  - Resolve in `PathGuard.init` (:140).
- [ ] **N36.** Tree, walk and cursor state:
  - `FilesGraphLevels.git` (:62).
  - `FilesGraphTree` `pathInSession`/`sessionInRoot`/`sessionNames` (:74-89).
  - `FileWalker.listedWalkRoot` (:111).
  - `GlobPageHeap.cursorPlace` (:54).
  - `FilesTreeWalk` `cursor`/`cursorItem` (:67, :228, :234).
  - Enums: `RootRepository { case none; case git(…) }`, `RootRelation { case disjoint; case rootInSession(String); case sessionInRoot(String, names:) }`, `WalkSource { case plain; case gitListed(root:) }`, and `PageStart`.
- [ ] **N37.** Engine outcomes written as "`nil` for the other case":
  - Grep `matches`/`files` (GrepEngine.swift:116, 120; Grep.swift:157, 161; use Grep.swift:249) → `GrepItems { case content([GrepLine]); case files([String]); case count }`.
  - Catalog hit `line`/`text`/`isMatch` (FilesGraphCatalog.swift:44-51) → `Hit { case name(path); case line(path, line, text, isMatch) }`.
  - `EditOutcomeProjection` (:157-165).
  - `FileChangeSet` `destinationPath`/`oldContent`/`newContent` (:81-87) → `FileChange { case add(new); case modify(old, new); case delete(old); case move(to, …) }`.
  - The outcome and plan fields of `PatchEngine` (:90-135, 305-323, 378), and Patch `movedTo`/`bytesWritten`/`hash` (Patch.swift:108-118).
  - The edit result `bytesWritten`/`encoding`/`lineEndings`/`hash`/`skipped`/`note` (Edit.swift:140-159) → `Commit { case none; case committed(…) }`.
  - `AtomicWriter.permissionBits` (:93).
  - `FileTransaction` `case made(URL, FileIdentity?)`/`case replaced(…, FileIdentity?)` (:36, :40).
  - `PatchParser` `case updateFile(movePath: String?)` (:111) → `UpdateTarget { case inPlace; case moveTo(String) }`.
  - Trash `trashPath`/`filesTrashed` (FilesToolOperations.swift:487, 491).

### Function parameters and returns whose `nil` has a meaning (not stored; fix with the type they feed)
- [ ] `PathGuard.init(workspaceRoot: = nil)`.