---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9asp2gpdtekvbyskn2dw1qe
  text: 'ACPAgent need C (2026-12-08): ACPAgent makes the snapshots and mcpServers endpoints with ITS stores today: the snapshot store, `SnapshotSessionKeys`, and the MCP server registry over its settings. The `GraphQLCatalogGroup` of snapshots and of mcpServers must therefore take the host''s store in its factory, so the host still gives the data, and its static SDL must not need a store.'
  timestamp: 2026-12-08T12:22:33.750316+00:00
- actor: claude-code
  id: 01m9avcwaxnt13p76r7amwzsvz
  text: |-
    Decided (coordinator, 2026-12-08), for step 3, so that they are not lost (no old forms after step 3):
    - Q-T1: at the session Trash pin, GraphQL keeps `ARCHIVED`/`archivedAt` and the tool keeps the state `archived`, mapped from `.trashed`/`trashedAt`. At step 3, rename them to `TRASHED`/`trashedAt` (and the tool state to `trashed`) with the group form. Each break goes to ACPAgent and TestudoApp.
    - Q-T2: the sessions feed gets a `removed` kind at step 3, in the shared feed form with Extras. Until then, Empty Trash deletes are sent as `changed`.
    - Path-keyed nouns (Extras fb1c3f4 / 95f0bae part 4): the file id is the relative path, the snapshot id is opaque, `show(id)`, `list(filter, first, after)` with an optional scope and `under:<path>`, and a partial read is `File.text(first:, after:) -> TextPage`.
  timestamp: 2026-12-08T12:52:29.661704+00:00
- actor: claude-code
  id: 01m9aydyra0smwn6pds42kvvkk
  text: |-
    ALL GO AT STEP 3 (coordinator, 2026-12-08). Each of these is a state that exists only until step 3, because the old Extras check (which goes at step 4) needs a tool operation for each standard verb, and the sessions management verbs leave the tool at step 3:
    - the alias `trash` of the session verb `remove`;
    - the tool verbs `remove` and `archive` of session;
    - the GraphQL state `ARCHIVED` and the field `archivedAt`, and the tool state `archived`;
    - the mapping of the receipt note `trashed` back to `archived` (`SessionsToolText.reason(of:)`).
    At step 3 the names become `trash`, `TRASHED`, `trashedAt` and `trashed`. No alias stays after step 3, and each break goes to ACPAgent and TestudoApp.
  timestamp: 2026-12-08T13:45:30.634821+00:00
- actor: claude-code
  id: 01m9ayr6kcph2a90j9358j6yxj
  text: 'Also at step 3 (ACPAgent''s proposal, 2026-12-08): the key `archived:` of the sessions search request becomes `trashed`, to match the registry''s `SearchableSession` key `trashed` and the user''s query form `is:trashed`. ACPAgent''s transcript search maps a session in the Trash to `archived = true` today and follows at its registry move. If card 01M9APSJ1KB087APV8G7AH429Q removes `SessionSearchRequest` first, this point goes with it.'
  timestamp: 2026-12-08T13:51:06.348290+00:00
- actor: claude-code
  id: 01m9azacmvd4vq7zmqmzdc6nw9
  text: |-
    Group FORM (coordinator, Extras design 5d50858 part 4, 2026-12-08): `GraphQLCatalogGroup.form` is `.catalog` or `.graph`. The code value comes with Extras card ^4n9qmey, with the default `.catalog`.
    - `git` and `environment` are `.graph`: no standard field is required.
    - `files`, `snapshots`, `mcpServers` and `sessions` are `.catalog`.
    In each form, a field with a standard name has the standard meaning, and `<group>Changed` and `cursor` apply when the group has changes. The composer does not read the form; only the group check does.
  timestamp: 2026-12-08T14:01:02.363475+00:00
- actor: claude-code
  id: 01m9b0z7ecq9hkx2phpbr772j2
  text: 'Router 98dce672 (^snydnn8, 2026-12-08): `SessionDeletionError` is public (Equatable, Sendable, LocalizedError). `emptyTrash` can throw `moveConflict(id:path:)`, `unreadableSession(path:)` and `duplicateSession(id:paths:)`; `errorDescription` names the path or the id. When the sessions group gets `emptyTrash`, map each case to a coded GraphQL error. Router c968512d: `SessionDeletionHost.deleteHostFiles(of sessions: [SessionSummary])`; Multitool does not conform to `SessionDeletionHost`, so no break.'
  timestamp: 2026-12-08T14:29:53.740791+00:00
- actor: claude-code
  id: 01m9b2wj7nyqqdmk22v0k9pz23
  text: |-
    STEP 3 FIRST HALF RELEASED (coordinator, 2026-12-08; /tmp/sah-shared/STEP3-first-half.md). Extras step 1 is complete at cd1567f. TO MAIN, for each of our groups (sessions, mcpServers, files, snapshots, git, environment):
    1. Pin Extras cd1567f or newer.
    2. The tool or capability gives its group (`GraphQLCatalogGroupProviding`); the example is Marketplaces 8c23274. State the form: `.graph` for git and environment, `.catalog` for the others. State `hasChanges` for a `.graph` group. `enable`/`disable` are not standard fields: use `update(input: { id, enabled })`. A mutation that takes nothing has no argument.
    3. The catalog test ALSO runs `GraphQLCatalogGroupConformance.problems(group:tool:noun:columns:exceptions:operations:hostMakesKey:)`. The old check stays until step 4.
    4. The standard `search` uses the registry's `searchPage` when its id comes; `Page.init` is public (Extras c92d66f).
    5. `EmptyTrashInput` becomes `EmptyTrash<Nouns>Input`. It is a RENAME and a BREAK: at the merge, send the id to testudoapp-a4 and the view kit.
    6. Marks from the field view only where they change nothing for a model today.
    NOT TO MAIN (the second half, on a BRANCH, both checks green, push the branch, wait for the release): `exposure:` on each operation; the empty model view; a mark that hides an operation. The rename of ARCHIVED and the removal of the session tool verbs are in this second half. During the hold, a new requirement of the OLD check is a named known issue on the step-5 card.
  timestamp: 2026-12-08T15:03:23.637191+00:00
- actor: claude-code
  id: 01m9b9bqvjg56crbjzsat96afv
  text: 'Registry main d13c18c (2026-12-08): c4c2a82 removes `search(intent:limit:)`, `Match`, `Match.score` and `Match.signals` (a break; Multitool main 7456609e has no caller, checked). e747f4b: `searchPage(query:filter:first:after:list:...) -> Page<SearchHit<Item>>` is the ONE form of each noun''s standard `search` field; it needs Extras c92d66f or later. d498023 adds `SearchHit.matchedKeys` and `SearchPage`/`SearchGroupPage.total`. The step-3 groups'' `search` fields (sessions, mcpServers, files) use `searchPage` at the registry pin move.'
  timestamp: 2026-12-08T16:56:32.370255+00:00
- actor: claude-code
  id: 01m9ba35027z4y96y8jw56twz0
  text: 'Unified search PART 2 (registry, 2026-12-08), at step 3: the standard search pages of our groups (sessions, mcpServers, files) give `rows: [SearchRow!]!` and `total: Int!`, from the registry helper `SearchHit.row(noun:)`. OPEN: a files search over a tree cannot give a cheap `total` (a full walk of every file at every page); raised with the registry.'
  timestamp: 2026-12-08T17:09:19.490262+00:00
- actor: claude-code
  id: 01m9ba3p4wpny963r7kec4aekm
  text: 'Agreed with the registry (2026-12-08): `total: Int` is NULLABLE, on the search page and on `SearchSection`. A page gives `total` only when the count is known with no extra work (sessions and mcpServers: yes). A files search over a tree and a web search give null; do not walk to count. The app shows "more" from `nextCursor`, and "N more" only when `total` is set.'
  timestamp: 2026-12-08T17:09:37.052800+00:00
- actor: claude-code
  id: 01m9bae99mqw5destxrx67qstw
  text: |-
    FINAL naming rule inside a group (coordinator, 2026-12-08), for each package:
    (1) A field drops its noun only when the noun IS the group's noun AND what is left is a verb of the noun table (`sessions { tag }`, `sessions { fork }`). A field that is not verb + noun keeps its package name (`pinnedSessions`, `recentSessions`, `sessionPage`, `inbox`). A field on another noun keeps it (`sendMessage`, `readInbox`).
    (2) The short form comes from the table's (verb, noun) through Extras' `ModelOperationName`, never from a split of camelCase.
    (3) The composer refuses a collision at build time (`duplicateGroupField`). A short name that equals a standard name IS that standard field.
    (4) The long form is accepted only as a model's input, rewritten with a warning. The generated map, the SDL descriptions and each document and test of ours show ONLY the short form.
    (5) TestudoApp's documents change at step 5, the same break as the group wrapper.
    Package root field names do not change; the group field delegates. HOLD the sessions group until Extras changes part 4; the mcpServers group goes on.
  timestamp: 2026-12-08T17:15:24.340608+00:00
- actor: wballard
  id: 01m9fvqfmbd7ggf466xeawpxs1
  text: 'STALE: step 3 is overtaken on main: each group gives a GraphQLCatalogGroup, the operations state exposure, the marks come from the field view (394778ce), EmptyTrashMCPServersInput, and SnapshotFileChange (461caf19).'
  timestamp: 2026-12-10T11:34:29.259615+00:00
depends_on:
- 01M9ASA3CZV559GZWD1SWAV13Q
- 01M9ASA7C9ZM7THXH989XVKF42
position_column: done
position_ordinal: ffffffffffad80
title: 'Step 3 (HELD): Multitool''s groups, exposure marks, marks from the field view, EmptyTrash<Nouns>Input'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. HELD until the coordinator releases step 3 for Multitool.
DEPENDS ON: the Extras step 1 ids; M1 and M2.
- [ ] sessions, mcpServers, files, snapshots, git and environment each give a `GraphQLCatalogGroup`.
- [ ] Each operation states `exposure:` from the decided table (card 01M9AS4A1JGD26VDAXB976CX9Q).
- [ ] The field marks come from the field view.
- [ ] Rename `EmptyTrashInput` to `EmptyTrash<Nouns>Input` (sessions, and each noun with the Trash).
- [ ] Rename the snapshots `FileChange` to `SnapshotFileChange` (Q11).
- [ ] The catalog tests move to the group check.
- [ ] Each break goes to ACPAgent and TestudoApp with its old and new line. #unified-namespace