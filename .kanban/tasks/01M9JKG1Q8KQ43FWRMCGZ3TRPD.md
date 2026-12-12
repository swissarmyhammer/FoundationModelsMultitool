---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jqt8mm1n7qa3v2xqxjf9at
  text: |-
    ### implement — changed
    - Main line: card-gz3trpd, fix commit 5f32c1c2, head 5c87d5f8 (origin/main merged). Full run on 5c87d5f8: 5753 tests in 437 suites passed, 1 known issue (pre-existing, "read inbox is a stated name outside the contract").
    - Choice: the File of trashFile gives null text and size. A rule names the file by its place in the session; no read of the Trash can meet it under every host shape.
    - Which configuration leaked (probe on the unfixed code): the inner-call check only, for all three rule shapes (read file anywhere, read file in a folder, reads in a folder), both doors. With field checks mounted (alone or with the inner-call check) and a rule that reads relative paths: no leak, denied before the move. The earlier "a folder rule does not block it" came from the test rule PersonRule, which reads absolute paths only; do not repeat that claim.
    - updateFile under the inner-call check with read file denied: find/replace refused (FILE_EDIT_NEEDS_READ); whole content returns only the content of the call. No change was needed.
    - Snapshot diffs (Snapshot.changes, also in take and rollback answers) leaked under the inner-call check only; fixed (the diff is hidden).
    - next: app branch full run (security/app-files-paths).
  timestamp: 2026-12-11T14:23:49.396681+00:00
- actor: claude-code
  id: 01m9jt4nq5e1wps0tpzqat0kat
  text: |-
    ### implement — changed
    - evidence: main card-gz3trpd head eab85495 (5762 tests passed, 1 known issue); app security/app-files-paths head b911ce2c (only the 10 pre-existing INVALID_QUERY failures and 3 known issues). Not pushed.
    - next: review.
  timestamp: 2026-12-11T15:04:27.621257+00:00
- actor: claude-code
  id: 01m9jwb6f69ph1jcr9nm4j4tz3
  text: |-
    ### implement — changed
    - evidence: main line, branch card-gz3trpd, head 53651e43 (not pushed): full run 5765 tests in 439 suites passed, 1 known issue. App line, branch security/app-files-paths, head 070323e6 (pushed): full run 5435 tests in 416 suites, 13 issues = 10 INVALID_QUERY failures that also occur on the untouched base d9c72594, plus 3 known issues.
    - last review fix: on app, a defaulted path query behind a host gate did not leak (execute refuses it with GATE_CANNOT_CHECK). A real leak was found and fixed on both lines: the sides of git diff through a link passed a folder rule and gave the text. A raw line break no longer hides a default (app only; main does not parse such a document). tools.git blame, log, show and diff give their paths from the first check (app only; main has no separate git verbs).
    - next: review. ACPAgent must give its gate endpoint.declaringTouchedPaths(checks).
  timestamp: 2026-12-11T15:42:58.534378+00:00
position_column: done
position_ordinal: ffffffffffec80
title: 'SECURITY: the File that trashFile returns shows the text of a file with read denied'
---
Found during ^kytx9nr; it is on main (33af7a70) and is not an edit or patch door, so that card did not change it. Proved with a probe test on branch card-uniformfail.

`mutation { files { trash(input: { id: "secrets/key.txt" }) { path text size } } }` returns the whole text. `File.text` of the result reads the item in the Trash (`FilesGraphResolver.trashFile` gives `url: trashPath`).

- With only the inner-call check of the host (`withInnerCallCheck`): the text is returned, both for a rule that denies `read file` of each file and for one limited to a folder.
- With field checks (`withGraphQLFieldChecks`): an unconditional rule denies the call (RULE_DENIED); a rule limited to a folder lets the text through, because the Trash path is not in the folder.

- [ ] Red test for the two host shapes and the two rules.
- [ ] The `text` and `size` of the returned File meet `read file` of the original path, or the result has no content.
- [ ] Remove the "Not closed" bullet in docs/SECURITY.md. #security #files #rules