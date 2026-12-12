---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ayxrseqa6apz67p35283s8
  text: 'Router f11db5d9 (^d0gz6qd, 2026-12-08) changes point 2: `index.md` reads and writes only `trashedAt`. An old file with only `archivedAt` reads as NOT trashed, and nothing is deleted. Multitool does not read `index.md`, so this pin move stays on Router 89fdc87d and is not delayed. The next pin move takes f11db5d9 or newer.'
  timestamp: 2026-12-08T13:54:08.814093+00:00
position_column: done
position_ordinal: ffffffffd680
title: 'Pin Router 89fdc87d, Extras 25d493e and registry 66ab5ff: the session Trash, K2 known issues'
---
Unblocked 2026-12-08: Router main 89fdc87d has the session Trash on Extras main 25d493e. Registry main is 66ab5ff (26fcbdd SearchableSession; d4df2ce INVALID_QUERY gives the place of the problem).
- [ ] Pin Router 89fdc87d, Extras 25d493e (or the newest Extras main that builds), registry 66ab5ff.
- [ ] Apply the session Trash patch: /private/tmp/claude-501/-Users-wballard-github-swissarmyhammer-FoundationModelsMultitool/b1f51bbc-1ed3-4d80-9608-d1c55844b4e4/scratchpad/session-trash-lane.patch (32 files, written against the older API). Fit it to the Router breaks:
  1. `RouterSessionDirectory.archive(_:by:)` becomes `trash(_:by:)`, `unarchive` becomes `putBack(_:by:)`, and there is a new `emptyTrash(_ ids: [ULID]?, by:) -> [ULID]`.
  2. `SessionFacts.archivedAt` becomes `trashedAt`.
  3. `SessionState.trashed`, `SessionSummary.trashedAt`, the events `.trashed`/`.putBack`/`.deleted`, and the error `.trashedSession`.
  4. `SessionQuery.trashed` defaults to false.
  5. NEW REQUIRED `SessionUsageStore.removeUsages(of:)` on each conforming store of ours.
  6. `SessionDeletionHost.deleteHostFiles(of:)` through `use(deletionHost:)`: delete our own files of a session there (host folder, snapshots, search items).
  7. `emptyTrash` refusals.
  8. A Put Back rename sends `.stateChanged`, `.factsChanged`, `.putBack`.
  9. The receipt note "trashed".
- [ ] Decided (Q-T1): GraphQL keeps `ARCHIVED`/`archivedAt` and the tool state `archived`, mapped from `.trashed`/`trashedAt`, until step 3. Rename no tool verb and no root field (the HOLD). `archive session` still works through our alias table.
- [ ] Decided (Q-T2): Empty Trash deletes go in the feed as `changed` until step 3 adds `removed`.
- [ ] K2 (Extras 67aeb60): wrap EXACTLY the problems of the sessions tool list (card 01M974KAJK61GNCH94T5AQ3YH1) and the files list (card 01M98QZ8DYPXPNPG8R693TYABS) in `withKnownIssue("<list>: no filter yet, card <id>")`, matched by these texts: "The operation list <nouns> has no parameter filter." / "The field Query.<nouns> has no argument filter." / "The field unknownKeys of <Item>Page is not [String!]!."
- [ ] Extras B f71c31f: a shared alias now gives a value to no parameter. Check our tests. Registry d4df2ce: update the INVALID_QUERY texts in the sessions and MCP query-error tests.
- [ ] Each break goes to ACPAgent and TestudoApp. Then: the sessions filter (01M974KAJK61GNCH94T5AQ3YH1) and step A (01M9AWD0DN2VKV9MWJWGAP81SS) follow on this pin. #sessions #extras