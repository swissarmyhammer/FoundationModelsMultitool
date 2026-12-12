---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jqtapfz59y7wgj389hg4ej
  text: |-
    ### implement — changed
    - Fixed in 5f32c1c2 (same commit as gz3trpd). Each first check of a file operation gets `readPaths`: the absolute resolved path of each file and folder it touches (patch: each header; removal of a folder: its content). An unreadable patch is refused with PATHS_NOT_CHECKED. One table: Tests/FoundationModelsMultitoolTests/LinkedFolderRuleTests.swift.
    - Host change needed (ACPAgent tunnel): a host that calls GraphQLGate.check on the files or git endpoint itself must pass endpoint.declaringTouchedPaths(checks). The package cannot add the paths to a gate that the host runs.
    - Limits: export session gets its resolved file in a question before the write, not in the first question; snapshot take and rollback name no path and ask about the work tree before they change it; a link changed between check and operation is not covered.
  timestamp: 2026-12-11T14:23:51.503562+00:00
- actor: claude-code
  id: 01m9js7jj9j234z1kbrjrdfbv5
  text: |-
    ### implement — changed (review of 5c87d5f8)
    - Main: commit 56754385 (head). Full run: 5759 tests in 437 suites passed, 1 known issue. origin/main merged (3529723d).
    - Fixed: a path from a variable default, input-object default or ID number now comes from Extras' effective arguments (GraphQLRootFields.select) after the package limits and the engine validation; undeterminable arguments are refused (PATHS_NOT_CHECKED). The own fragment walk is gone (it overflowed on a cycle).
    - App line (security/app-files-paths): its Extras applies no variable default, so the defaults are applied from the document before select and before the composed field gate; a host that gates the endpoint itself gets PATHS_NOT_CHECKED for a files mutation whose path comes only from a default.
  timestamp: 2026-12-11T14:48:34.121269+00:00
- actor: claude-code
  id: 01m9jt4ms90stzd5f85115y7zk
  text: |-
    ### implement — changed (re-review of 56754385)
    - evidence: main card-gz3trpd head eab85495, full run 5762 tests in 438 suites passed, 1 known issue. App security/app-files-paths head b911ce2c, full run 5431 tests in 415 suites, 13 issues = 10 INVALID_QUERY failures that the untouched base d9c72594 also has, and 3 known issues.
    - Fixed: the path reader gives `select` only the file root fields of the operation that runs, so another group's input no longer becomes PATHS_NOT_CHECKED; the dead walk functions are gone. Test: OtherGroupPathWalkTests.
    - next: review.
  timestamp: 2026-12-11T15:04:26.665876+00:00
- actor: claude-code
  id: 01m9jwb7t9v0w92et2vd62rhts
  text: |-
    ### implement — changed
    - evidence: card-gz3trpd head 53651e43 (not pushed), 5765 tests in 439 suites passed, 1 known issue; security/app-files-paths head 070323e6 (pushed), 5435 tests in 416 suites, 10 pre-existing INVALID_QUERY failures and 3 known issues.
    - every check of a file operation gets the resolved paths under readPaths; git diff sides are included.
    - next: review.
  timestamp: 2026-12-11T15:42:59.913692+00:00
position_column: done
position_ordinal: ffffffffffed80
title: 'SECURITY: a delete through a link to a folder misses a rule on that folder'
---
Found during ^kytx9nr (probe on branch card-uniformfail); it is on main too and has another cause than the missing-path finding of that card.

With `<root>/alias` a link to `secrets`, and a host rule that denies each change under `<root>/secrets/`: `tools.files.trash({ path: <root>/alias/key.txt })` and `removeFile(input: { path: "alias/key.txt" })` delete `secrets/key.txt`. `write` through the link is refused ("Symlinks are not allowed").

Cause: the check of a delete gets the path as the caller wrote it, and a delete asks no second question with the reached path (only a patch calls `ReadReach.require`). Not checked: `removeFolder`, `addFolder`, and whether the rule engine of the host resolves links itself.

- [ ] Red test for trash, removeFile and removeFolder through a link.
- [ ] Each change that the guard lets through a link asks with the reached path before it changes the disk. #security #files #rules