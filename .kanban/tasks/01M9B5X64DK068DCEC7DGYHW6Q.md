---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b71jbjfs0emkk928hfq8a5
  text: 'Decided (coordinator, 2026-12-08), the files group: option (b). Change `files`, `file` and `File.text` IN PLACE to the group''s standard form, as ONE named break, with no new names and no second rename: `files(path, filter, first, after): FilePage!`, `file(id: ID!): File` (id = the relative path), `File.text(first:, after:) -> TextPage`. Build it on a BRANCH on top of the files noun tool lane, and push the branch. The MERGE to main waits for the coordinator''s word, which comes when TestudoApp''s package move is on its main; then TestudoApp changes FileLibrary.swift in the same hour. testudoapp-a4 has the planned old and new lines; send the exact SDL at the branch push. Also decided: snapshots reuse `Checkpoint` (id `<sessionId>:<index>`, opaque, with `sessionId: ID!`), `SnapshotPage`; no `sessionId` = the session of the call; `TakeSnapshotInput { sessionId: ID!, label: String }`. Git and environment: test with a tool with no operations until Extras has a form of the group check for a graph with no tool.'
  timestamp: 2026-12-08T16:16:01.906956+00:00
- actor: claude-code
  id: 01m9bdqmjb5sj8x40jxptmbfw9
  text: 'SnapshotViewKit (2026-12-08): the `Checkpoint` → `Snapshot` rename BREAKS SVK main: Sources/SnapshotViewKit/Model/TimelineDocuments.swift:136 `fragment CheckpointFields on Checkpoint`, used by the Fill, Checkpoint and RollbackTimeline documents. SVK follows our main by branch, so it fails at our merge. SVK card ^44qz52p prepares `on Snapshot` on a branch and tests it against step3b-files-snapshots-git-env. MERGE this branch only when the coordinator says that SVK (and TestudoApp) are ready, and send snapshotviewkit-97 the main id at once; SVK pushes right after.'
  timestamp: 2026-12-08T18:12:56.523432+00:00
- actor: claude-code
  id: 01m9bnn6kkb1td38mmn68njjbg
  text: |-
    NEW MERGE CONDITION from the coordinator. The files group does NOT go to main before all of these hold:
    (a) Extras' `GraphQLCatalogGroup.derivedFieldMarks(...)` is on Extras main, and our groups give it from `fieldMarks`. Each standard field and each declared extra field gets its operation from the one declaration; `update` gets the set edit/enable/disable/tag/untag.
    (b) A read of a file's text through the group carries the operation `read file`: `file(id:) { text }` and every other field that gives content. In the sessions group, a read of a session's transcript carries `read session`. In snapshots, every field that gives file content (a diff) gets a mark too.
    (c) A test through `GraphQLGate`, with a check that denies `read file`, shows that the query is denied.
    Mutations: Extras has `checkUnresolved` (2749bfe).
    Open point sent to Extras: the gate checks ROOT fields only. Content fields such as `File.text`, `Snapshot.changes` and `Session.messages` are NESTED, so today they cannot carry their own mark.
  timestamp: 2026-12-08T20:31:25.299744+00:00
position_column: done
position_ordinal: ffffffffea80
title: 'Step 3b: the files, snapshots, git and environment groups and the group check'
---
Parent: 01M9ASBPMC6CKEK9GSXRVD4668 (step 3; read its comments). First half only, to main. /tmp/sah-shared/STEP3-first-half.md.
- [ ] Each capability gives its `GraphQLCatalogGroup` (`GraphQLCatalogGroupProviding` on the capability or its tool):
  - files: `.catalog`, the path-keyed form of Extras 95f0bae/fb1c3f4 part 4 (id = the relative path, `list(filter, first, after)` with an optional `path` scope, `show(id)`, `File.text(first:, after:)`, `search` = the files search op, `trash` = the macOS Trash);
  - snapshots: `.catalog`, opaque snapshot id, `takeSnapshot` and `rollbackSnapshot` as extra mutation fields, optional `sessionId` scope;
  - git: `.graph`, `hasChanges` false (card 01M9AX34RMMMEDS0S7HDC0CPE0);
  - environment: `.graph`, `hasChanges` false.
  Attach GitGraph and EnvironmentGraph only as groups; today's `graphQLEndpoints` lists stay as they are.
- [ ] Where the path-keyed form needs new root fields beside today's (files `files(filter,first,after)`, `searchFiles`, snapshots `snapshots`/`snapshot`), ADD them; remove nothing (step 5).
- [ ] Rename the snapshots `FileChange` to `SnapshotFileChange` (Q11). This is a BREAK of the snapshots SDL: send the id to testudoapp-a4 and the view kit at the merge.
- [ ] The tests ALSO run `GraphQLCatalogGroupConformance.problems(...)`; the old checks stay. A problem that needs the second half is a named known issue with this card id.
NOT here: `exposure:`, removing tool verbs. #unified-namespace