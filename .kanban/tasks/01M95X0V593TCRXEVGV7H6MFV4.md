---
comments:
- actor: claude-code
  id: 01m967g30rfrc8c17nwk3bcznk
  text: |-
    Research and decisions:
    - The endpoint has the mutations already (a78f80c2, 598103a0, 972681ed, e9ddc866). The text "read-only today" of this card is old. This work changes only `addFile` and `updateFile`.
    - `FilesGraphChangeFeed.record` runs the mutations one after the other. The check of `addFile` runs in that same turn, so no other mutation can make the file between the check and the write.
    - `addFile` gives `FILE_EXISTS` also for a folder or a package at the path, because the tree gives them as items with that path as the id.
    - `updateFile` with `content` and an edit parameter gives `INVALID_FILE`. The contract says that `content` is used in place of the separate fields, and the Skills package (SkillWriteFields) refuses the two together also. `updateFile` with none of them gives `INVALID_FILE`, as the `edit` verb gives a correction.
    - The check of the path comes first: a path with no file gives `NOT_FOUND`.
  timestamp: 2026-12-06T17:47:45.560554+00:00
- actor: claude-code
  id: 01m968g22h6t59kyahv1vz57jw
  text: |-
    ### implement — changed
    - evidence: commit 742f92409bae9452092243937b5d4ebb86d900ce on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed, not merged). 5 files: FilesGraphMutations.swift, FilesGraph.swift, FilesGraphMutationTests.swift, Goldens/files.graphql, docs/GUIDE.md. RED: 13 issues in 103 tests, each one because the behavior was not there. Full `swift test`: 3488 tests in 295 suites passed.
    - discovery: the mutations run in one line, but a verb of the model (`tools.files`) does not use that line. Thus a model write at the same moment is not in the guarantee of `FILE_EXISTS`. The `patch` verb has the same check before its write.
    - next: review, then merge.
  timestamp: 2026-12-06T18:05:13.169155+00:00
- actor: claude-code
  id: 01m968vxctgnw55hxks9ax8qmm
  text: |-
    ### implement — changed
    - evidence: commit a8450849d061fd28a1d0397f58928a7b904e634d on top of 742f9240, on the branch worktree-agent-a9992ba94a11c66f1 (local). It closes the gap of the last step record. 6 files: AtomicWriter.swift, Write.swift, FilesGraphMutations.swift, AtomicWriterTests.swift, FilesGraphMutationTests.swift, docs/GUIDE.md. RED: 6 issues in 91 tests, and the file of the other writer was lost. GREEN: 91 tests passed. Full `swift test`: 3492 tests in 295 suites passed.
    - how: `AtomicWriter` renames the temporary file with `renamex_np` and `RENAME_EXCL`, and `EEXIST` gives `FILE_EXISTS`. The option is internal. `tools.files.write` still replaces a file. The tests use a fixed order: stage, then the other writer, then the commit.
    - limit: on a volume whose file system does not support `RENAME_EXCL`, `addFile` gives `INVALID_FILE` and replaces nothing.
    - next: review, then merge.
  timestamp: 2026-12-06T18:11:41.594537+00:00
- actor: claude-code
  id: 01m969wh2rfm9ksmg2mg3sgyrc
  text: |-
    ### review — findings
    - evidence: `review sha e9ddc866..a8450849`: the engine gave 0 findings (7 tasks attempted, 0 failed; `files.graphql` and `docs/GUIDE.md` have no validator, and I read them by hand). The directed comparison gave 1 finding: Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:229. `RENAME_EXCL` gives `ENOTSUP` on exFAT and FAT16, so `addFile` can make no file there.
    - checked and good: `EEXIST` gives `FILE_EXISTS` on APFS, HFS+, exFAT and FAT16; the temporary file is removed on each failure path of the write; a refused write gives the journal no change; `renamex_np` with the flags 0 replaces a file as `rename` does, so `write`, `edit` and `patch` do not change; `updateFile` gives `NOT_FOUND` and `INVALID_FILE` as the card says.
    - not done: no build and no test run, because builds are on hold.
    - next: implement the fallback for `ENOTSUP`, then review again.
  timestamp: 2026-12-06T18:29:30.328060+00:00
- actor: claude-code
  id: 01m969x16w95bmacn9a75q5and
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — commits 742f9240 and a8450849 (branch worktree-agent-a9992ba94a11c66f1)
    - test: green — swift test, 3492 tests in 295 suites passed
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:229
  timestamp: 2026-12-06T18:29:46.844885+00:00
- actor: claude-code
  id: 01m96a51rtsjewpczjd9xawjx9
  text: |-
    ### implement — changed
    - evidence: commit 09ea69d1ddc4240f2727b3ab75a8b92ced18f406 on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed, not merged), on top of 0b116727 of ^mws9fp3. 4 files: AtomicWriter.swift, FileTransaction.swift, AtomicWriterTests.swift, FileTransactionTests.swift. It corrects the one review finding. RED: 12 issues in 39 tests, with "Operation not supported". Full `swift test`: 3521 tests in 296 suites passed.
    - the fallback: an `ENOTSUP` of the exclusive rename makes the destination with an exclusive `open`, copies the bytes and the properties with `fcopyfile`, then removes the temporary file. It never replaces a file. A manual run of the same code on an exFAT disk image made, refused, undid and ended correctly. No disk image is in the test suite.
    - limit: on such a volume the write is not atomic. A reader can see a part of the bytes until the copy ends, and a crash can leave that part.
    - docs/GUIDE.md did not give the old limit, so it has no change.
    - next: review, then merge.
  timestamp: 2026-12-06T18:34:09.562566+00:00
- actor: wballard
  id: 01m96afcgvhx62d1aedr2ven92
  text: |-
    ### review — findings
    - evidence: `review sha 09ea69d1~1..09ea69d1`: the engine gave 4 findings (7 tasks attempted, 0 failed), and the directed check gave 1 more. 5 findings: Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:305, :306, :378, :384, and Tests/FoundationModelsMultitoolTests/AtomicWriterTests.swift:176.
    - checked and good: the exclusive `open` never replaces a file, and `EEXIST` gives `DestinationExistsError`; each descriptor is closed one time on each path; `AtomicWriter.write` and the patch discard the temporary file after a failure; on exFAT the `._` file of the extended attributes goes away with its file.
    - tool rules: five rules of `code-hygiene` found no FileTransaction.swift and no FileTransactionTests.swift in the main checkout. I ran their scripts on the 4 files in the worktree: 0 findings.
    - not done: no build and no test run, because other agents use the build slot.
    - next: implement the 5 findings, then review again.
  timestamp: 2026-12-06T18:39:48.251726+00:00
- actor: claude-code
  id: 01m96ag7bp7851xnsw3d6pe1v3
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 4 files
    - test: green — swift test, 3521 tests in 296 suites passed
    - commit: 09ea69d1 (branch worktree-agent-a9992ba94a11c66f1)
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:305, :306, :378, :384, Tests/FoundationModelsMultitoolTests/AtomicWriterTests.swift:176 (the finding of iteration 1 is corrected)
  timestamp: 2026-12-06T18:40:15.734335+00:00
- actor: claude-code
  id: 01m96awrgxj2esvkf3q0wjw44k
  text: |-
    ### implement — changed
    - evidence: commit a2de68ed8b19c8ae2fa475281862987bc93e37f5 on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed, not merged), on top of 09ea69d1. 8 files: AtomicWriter.swift, FileTransaction.swift, PatchEngine.swift, Write.swift, AtomicWriterTests.swift, FileChangeSetTests.swift, FileTransactionTests.swift, FilesWriteTests.swift. It corrects the five findings of 12:35. RED: 22 issues in 123 tests, each one because the behavior was not there. Full `swift test`: 3531 tests in 296 suites passed.
    - the same cause in other places, also corrected: the undo of a patch removed or replaced a file by its path with no identity check; the correction of the `write` verb dropped the path of a file that stays; `FileTransaction.remove` could move a folder away; a temporary file that stayed gave no log record.
    - limits: the identity check and the next unlink or rename are two calls, so a writer that replaces the file between them can lose its file. A writer that changes the file in place keeps the same identity, so the check does not see it.
    - next: review, then merge.
  timestamp: 2026-12-06T18:47:06.525237+00:00
- actor: claude-code
  id: 01m96jn2qhf22gvx7stwxbe55r
  text: |-
    ### review — findings
    - evidence: `review sha 09ea69d1..a2de68ed`: the engine gave 2 findings (14 tasks attempted, 0 failed, 6 refuted): Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:822 and Tests/FoundationModelsMultitoolTests/FileTransactionTests.swift:114. The directed check gave no more findings.
    - checked and good: the code corrects the six earlier findings. A cleanup or a restore that fails gives the path in `leftFiles`, and the identity check protects the file of another writer. The second helper for the permissions is gone.
    - measured: on an exFAT disk image, the identity of a file from the exclusive `open` stayed the same after the close and after 300 other new files, also for an empty file. The identity of an empty file changes with a plain rename, but no undo on exFAT uses that identity.
    - tool rules: five rules of `code-hygiene` found no FileTransaction.swift and no FileTransactionTests.swift in the main checkout. I ran their scripts on the 8 files in the worktree: 0 findings.
    - not done: `dead-code-swift` reads the build of the main checkout, so it did not judge the branch. I ran no build and no test of my own.
    - next: implement the 2 findings, then review again.
  timestamp: 2026-12-06T21:02:43.441854+00:00
- actor: claude-code
  id: 01m96jnj01y0g5wpkpb48zpkd9
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — the failure paths of the file writes
    - test: green — swift test, 3531 tests in 296 suites passed
    - commit: a2de68ed
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:822, Tests/FoundationModelsMultitoolTests/FileTransactionTests.swift:114 (the two findings are new)
  timestamp: 2026-12-06T21:02:59.073708+00:00
- actor: claude-code
  id: 01m96jz8q44c68a26ch5p0n50j
  text: |-
    ### implement — changed
    - evidence: commit cc699ad5f3f8e0a2bbb329b6ff4fd55d536e0cf1 on top of the merge commit 22619e1d (main 7934caf7), on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed). 6 files: PatchEngine.swift, AtomicWriterTests.swift, FileChangeSetTests.swift, FileTransactionTests.swift, FilesWriteTests.swift, docs/GUIDE.md. RED: 2 tests of 120 failed, because the correction said that the undo failed. Full `swift test` on the merged code: exit code 0, 3573 tests in 299 suites passed, 0 compiler warnings.
    - The message for an undo that succeeds after a step that left a file: "The patch failed, and no other change of the patch stays on disk.", then the location of each left file, then the cause.
    - next: review.
  timestamp: 2026-12-06T21:08:17.252752+00:00
- actor: claude-code
  id: 01m96kgh4mj3em4nze5pfe6yxw
  text: |-
    ### review — findings
    - evidence: `review sha 22619e1d..cc699ad5`: the engine gave 2 findings (7 tasks attempted, 0 failed, 0 refuted), both at Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:1204 (`duplication/duplication` and `reuse/reuse`). One shared helper for the join corrects the two.
    - checked and good: the code corrects the two findings of 14:32. The message of a failed undo is used only when the undo fails. A patch that is undone, but whose failed step left a file, has its own message, and a fixed-order test compares the full text. The tests of the undo are two tests with the step as an argument, and the three steps keep their checks. The second copy of the permissions read and the copies of the failing file system calls are gone.
    - not a finding, because the range does not change these lines: three texts still say that a patch that fails changes no file, with the failed undo as the only exception. They do not give the third limit that docs/GUIDE.md now gives (the failed write can leave a file). The texts are the description of `patchFiles` in FilesGraphMutations.swift:666 (and Goldens/files.graphql:406), the doc comment of `PatchEngine` at PatchEngine.swift:48, and the doc comment at Patch.swift:158.
    - tool rules: five rules of `code-hygiene` found no FileTransactionTests.swift in the main checkout. I ran their scripts on the 5 Swift files in the fixed copy: 0 findings.
    - card correction: my first write of the description used an old copy of the card, and it cleared the two marks of the implementer in the section of 14:32. A second write put the two marks back.
    - not done: I ran no build and no test of my own.
    - next: implement the 2 findings, then review again.
  timestamp: 2026-12-06T21:17:42.932427+00:00
- actor: claude-code
  id: 01m96kkc4zks2brj7v1q6jae7a
  text: |-
    ### finish iteration 4 — findings
    - implement: changed — 6 files
    - test: green — swift test, 3573 tests in 299 suites passed
    - commit: cc699ad5
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:1204 (duplication/duplication and reuse/reuse, one cause, new)
  timestamp: 2026-12-06T21:19:16.127760+00:00
- actor: claude-code
  id: 01m96m61s35rap262bg88gb35h
  text: |-
    ### implement — changed
    - evidence: commit d6e95d2ce4cd260bc23b401b664f02a35236ee38 on top of 48a20494, on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed). 5 files: PatchEngine.swift, Patch.swift, FilesGraphMutations.swift, Goldens/files.graphql, docs/GUIDE.md. The test is one filtered run for this commit and the next one (5fc78408): exit code 0, 730 tests in 96 suites passed, 0 compiler warnings.
    - The two messages use the private helper `Messages.joined`.
    - The old claim "a patch that fails changes no file" is corrected in the schema description of `patchFiles`, the golden, the doc comments of PatchEngine (the type, `Failure.corrective`, `committedOutcomes`, `commit`) and of Patch, the description of the `patch` verb and the description of `PatchResult`.
    - next: review.
  timestamp: 2026-12-06T21:29:28.099768+00:00
- actor: claude-code
  id: 01m96mcnaft0n26bp3vftz24g3
  text: |-
    ### review — clean
    - evidence: `review sha 48a20494..d6e95d2c`: the engine gave 0 findings (7 tasks attempted, 0 failed, 0 refuted, 3 files reviewed). No validator matches docs/GUIDE.md and Goldens/files.graphql, so I read their changes by hand.
    - checked and good: `Messages.undone(after:leftFiles:)` and `Messages.undoFailure(after:leftFiles:)` use the one private helper `Messages.joined`. The order of the parts and the text of the two messages are the same as before. This corrects the two findings of 15:07.
    - checked and good: the schema description of `patchFiles`, the golden, the doc comments of PatchEngine and Patch, and the description of the verb agree with the code of `StagedPatch.commit`. A search of d6e95d2c found no old text without its limits. docs/GUIDE.md keeps the sentence, with "with the limits below".
    - tool rules: I ran the five scripts on the 3 changed Swift files in the fixed copy of 5fc78408: 0 findings.
    - not done: I ran no build and no test of my own.
    - next: the full test run, then the merge of the branch. The commit is not in main yet.
  timestamp: 2026-12-06T21:33:04.719096+00:00
- actor: claude-code
  id: 01m96md6p6rqfj1c4wzbd5cn9j
  text: |-
    ### finish iteration 5 — clean
    - implement: changed — 5 files
    - test: green — the files suites, 730 tests in 96 suites passed; the full run follows on the merged code
    - commit: d6e95d2c
    - review: clean — 0 findings, 10 earlier findings checked
  timestamp: 2026-12-06T21:33:22.502609+00:00
depends_on:
- 01M95X0T4PJ19AH8HM3JGM4QRF
position_column: done
position_ordinal: ffffffffb980
title: '`addFile` and `updateFile` in the `files` endpoint'
---
The `files` endpoint is read-only today. Each mutation uses the one `FileContext` and the `PathGuard` of the verbs, so the endpoint and `tools.files` obey the same limits. A file has no `layer`, no `enabled` and no diagnostics.

- [x] `addFile(input:)` does the work of `tools.files.write` for a path that has no file. A path that has a file gives `FILE_EXISTS`.
- [x] `updateFile(input:)` does the work of `write` (the full `content`) and of `edit` (the anchored spans) for a path that has a file.
- [x] The parameter names are the names of the verbs: `path`, `content`, and the edit parameters.
- [x] The answer is the `File` after the write.
- [x] Tests, docs and the schema fixture.

## Context

This task is one part of one piece of work on eight packages: the model tool and the GraphQL endpoint of each catalog noun get one shape, and the marketplaces get their own package. The full design is in the TestudoApp repository: `features/catalog-contract.md` and `features/decisions.md` (D249, D250, D251). The contract below is a copy. Build exactly these names, so each package agrees with the others. If the contract and this task do not agree, or the contract does not cover a case, stop and ask the TestudoApp coordinator; do not select a name of your own.

The verbs and the endpoint of the files are in `Sources/FoundationModelsMultitool/Capabilities/Files` (`FilesCapability`, `FilesGraph`, `FilesGraphSchema`, `FilesGraphChanges`, `FileContext`, `PathGuard`).

### The rules

1. The tool and the endpoint of one noun have the same parameter names and the same aliases.
2. A package writes the names and the aliases of a noun one time, in one table that the operation resolver and `GraphQLNameRules` both read (EXTRAS-13).
3. When a name changes, the old name stays as an alias on the two sides. No caller breaks (D86).
4. The contract is for the catalog. An operation that runs work (`start agent`, `send agent`, `use skill`, `run script`) stays only in the tool.

### The operations of the tool

In the table, `<noun>` is the singular and `<nouns>` is the plural. Each operation accepts the two numbers.

| Operation | Aliases of the verb | Parameters |
|---|---|---|
| `list <nouns>` | `all` | none |
| `show <noun>` | `get` | `id` |
| `add <noun>` | `create`, `new` | `id`, `layer`, the fields of the noun, `content` |
| `edit <noun>` | `update`, `change` | `id`, `layer`, the fields of the noun, `content`, `path` |
| `remove <noun>` | `delete`, `rm`, `del` | `id`, `layer` |
| `enable <noun>` | none | `id` |
| `disable <noun>` | none | `id` |
| `list diagnostics` | `all` | none |

### The fields of the endpoint

| Root | Field | Aliases |
|---|---|---|
| Query | `<nouns>` | `list<Nouns>`, `all<Nouns>` |
| Query | `<noun>(id:)` | `get<Noun>`, `show<Noun>` |
| Query | `diagnostics` | `listDiagnostics` |
| Query | `cursor` | none |
| Mutation | `add<Noun>(input:)` | `create<Noun>` |
| Mutation | `update<Noun>(input:)` | `edit<Noun>` |
| Mutation | `remove<Noun>(input:)` | `delete<Noun>` |
| Subscription | `changes(after:)` | `<noun>Changes`, `<nouns>Changes`; `since` for `after` |

- Enable and disable are `enabled` in the input of `update<Noun>`. There is no separate mutation.
- The subscription gives the shared `IDChange` type: `cursor`, `at`, `added`, `changed`, `removed`. A cursor that cannot resume gives `RESYNC_REQUIRED`.
- Each mutation refuses a viewer with the trust `external` with `EXTERNAL_CLIENT_READ_ONLY`.

### The parameters

These names are the same in an operation, in an argument and in an input field.

| Name | Meaning | Aliases |
|---|---|---|
| `id` | The key of the item. | `name`, `<noun>Name`, `<noun>Id`, `<noun>ID`; `path` is the key of a file, with `id` as an alias |
| `layer` | The layer to read or write. | `source`, `target` |
| `enabled` | False for an item that is off. | none |
| `description` | The description of the item. | `sentence` for a rule |
| `body` | The Markdown body of the file of the item. | none |
| `content` | The full text of the file of the item. It is used in place of the separate fields. | `text` |
| `path` | Another file of the folder of the item, relative to that folder. | `document`, `file` |

- The values of `layer` are upper case in the endpoint and lower case in the tool, and the tool accepts the two: `USER`, `PROJECT`, and for a read also `DEFAULTS`, `MARKETPLACE` and `BUILT_IN`. A rule has also `FOLDER` and `AGENT`; `everywhere` is an alias of `USER`.
- A write with no `layer` writes `USER`.

### The state operations

A noun whose items come from a remote source has state operations. Today only `marketplace` has them. They are not catalog operations, and they are in the tool and in the endpoint.

| Operation of the tool | Aliases of the verb | Parameters | Mutation of the endpoint | Aliases |
|---|---|---|---|---|
| `check <nouns>` | `status` | `id` (optional: all the items when absent) | `check<Nouns>(input:)` | `<noun>Status` |
| `sync <noun>` | `refresh`, `pull` | `id` (optional), `force` | `sync<Noun>(input:)` | `refresh<Noun>` |
| `pin <noun>` | none | `id`, `sha` | `pin<Noun>(input:)` | none |
| `unpin <noun>` | none | `id` | `unpin<Noun>(input:)` | none |

- `update` is not an alias of `sync`: it is the alias of `edit`.
- Each item has the state fields `currentSha`, `latestSha`, `pinnedSha`, `syncedAt` and `syncError`. Each one is null when it is not known.
- `check` reads the remote and gives the items with a new `latestSha`. It installs nothing. `sync` installs the newest snapshot.
- A sync that ends gives one change in `changes(after:)`, with the id in `changed`.
- Each of the four mutations refuses an external client. A child agent run can `check`, but cannot `sync`, `pin` or `unpin` (D193).

### The content of a marketplace

A marketplace item has the fields `skills`, `agents` and `profiles`: the ids of the items that it gives. `show marketplace` gives the same three lists.

### The item

Each item has these fields: `id`, `name`, `description`, `body`, `path`, `layer { name root }`, `enabled` and `diagnostics`. A noun adds its own fields.

An item that comes from a marketplace has `marketplaceId`, the id of that marketplace; it is null for a local item. The older `marketplace` fields of `Agent` and `Skill` stay as they are.

Not each field applies to each noun:

| Noun | `layer` | `enabled` | `diagnostics` |
|---|---|---|---|
| `agent`, `skill`, `rule` | yes | yes | yes |
| `marketplace` | no: the list is one setting | yes | yes |
| `profile` | yes | no | yes |
| `file` | no | no | no |

A noun gives no operation and no field for a column that says no, and the conformance check knows this table.

The payload of `remove<Noun>` has `id`, `layer`, and the item that applies after the remove, or null.

### The diagnostics

One type, from the GraphQL toolkit of Extras: `code` (UPPER_SNAKE), `severity`, `id` (the id of the item, or null), `path` and `message`. The severity is `ERROR` (the item does not load), `WARNING` or `ADVISORY`.

### The error codes

`NOT_FOUND`, `<NOUN>_EXISTS`, `<NOUN>_READ_ONLY`, `INVALID_<NOUN>`, `EXTERNAL_CLIENT_READ_ONLY` and `RESYNC_REQUIRED`. A noun adds a code only for a failure that these codes do not cover.

### The order of the work

One package at a time, in the dependency order:

1. FoundationModelsExtras: the one alias table, the shared diagnostic type and the conformance checks.
2. FoundationModelsMarketplaces: the new package, the engine, the profile layer, the `marketplaces` endpoint and the `marketplaces` tool, with the state operations.
3. FoundationModelsSkills.
4. FoundationModelsAgents.
5. FoundationModelsRules.
6. FoundationModelsMultitool.
7. FoundationModelsACPAgent.
8. TestudoApp.
9. FoundationModelsExtras again: remove the `Marketplace` targets and libgit2.

## Review Findings (2026-12-06 12:23)

> Scope: `review sha e9ddc866..a8450849` — reviewed the diffs only. The engine reviewed 6 files and gave 0 findings. The item below comes from the directed comparison of the exclusive write with this card, and it was measured on disk images.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:229` `card/addFile` — `addFile` can make no file at all on a volume that does not support `RENAME_EXCL`. On an exFAT volume and on a FAT16 volume of this Mac, `renamex_np` with `RENAME_EXCL` gives `ENOTSUP` ("Operation not supported") for a destination that is absent. With the flags 0, the same rename is good. `rename` maps only `EEXIST`, so `ENOTSUP` becomes an `AtomicWriteError`, and the client gets `INVALID_FILE` with "The file could not be written" for a correct input. Before this range, `addFile` made the file there, and `tools.files.write` still makes it. Thus `addFile` does not do "the work of `tools.files.write` for a path that has no file", as this card says. When the exclusive rename gives `ENOTSUP`, make the destination with another exclusive step (for example `open` with `O_CREAT` and `O_EXCL`, then write the bytes, and remove the file that this call made if the write fails). Map `EEXIST` of that step to `DestinationExistsError`, and never use a rename that replaces. Remove the temporary file on each path. Add a fixed-order test of the fallback that does not need a special volume, and correct the doc comment of `rename`, which says that such a filesystem fails the rename.

## Review Findings (2026-12-06 12:35)

> Scope: `review sha 09ea69d1~1..09ea69d1` — reviewed the diffs only — lines this change added or modified. 4 file(s) reviewed, 0 not reviewed. The engine gave 4 findings. The item at `AtomicWriter.swift:306` with the rule `card/addFile` comes from the directed check of the fallback, and it was measured on an exFAT disk image.

> Five tool rules of `code-hygiene` (`disallowed-constructs-swift`, `function-length-swift`, `idioms-swift`, `magic-numbers-swift`, `missing-docs-swift`) found no `FileTransaction.swift` and no `FileTransactionTests.swift` in the main checkout. The scripts of these rules were run by hand on the 4 files in the worktree: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:305` `completeness/public-output-contract` — The catch in moveWithExclusiveCreate ignores the result of chflags. If chflags fails, the flag that the copy gave the destination stays set. The following `try? unlinkFile(at: destination)` then fails without any report. The destination file stays on disk, which breaks the change's own rule that a write that fails leaves no file. The caller gets only the original error and is not told that a file was left behind. Check the result of chflags. If it fails, or if the unlink fails, add the path of the left-over destination to the thrown AtomicWriteError so the caller knows that a file remains. Add a test where the copy sets a flag that cannot be cleared, and assert the error and the path reported.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:306` `card/addFile` — A write that fails can remove the file of another writer. The catch in `moveWithExclusiveCreate` clears the flags and removes the file by its path, and it does not check that the file at that path is the file that this call made. The exclusive `open` protects only the start of the copy. While the copy runs, another writer (for example `tools.files.write`, which renames onto the path) can replace the new file. If the copy then fails, for example with `ENOSPC`, or if the removal of the source fails, `chflags` and `unlink` hit the file of the other writer, and its bytes are lost. This was measured with the same system calls on an exFAT volume: after the failure, the file of the other writer was gone. The doc comment says that only the file that this call made goes away. Before the close of the output descriptor, and after the copy, read the identity of the new file with `fstat` (`st_dev` and `st_ino`). In the catch, use `lstat` on the destination, and clear the flags and remove the file only when the identity is the same. Do not read the identity before the copy: on exFAT, the `st_ino` of an empty file changes when it gets its first bytes. Add a fixed-order test: the `copy` step renames a file of another writer onto the destination and then gives `ENOSPC`, and the bytes of the other writer must stay.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:378` `completeness/public-output-contract` — The restore step in the catch of exchangeWithRenames ignores its failure with `try?`. If another writer makes the destination during the exchange, step 2 fails with EEXIST. The restore then fails too, because the destination is occupied. The original file stays at the hidden `aside` path. The function still throws only the DestinationExistsError, so the caller gets no sign that the original file was moved. This breaks the documented contract that the renames before the failed one are undone. Do not discard the restore error. When the restore fails, throw an AtomicWriteError that names the hidden `aside` path, so the user can find the original file. Add a test that creates the destination between the two renames, using a RenameSteps hook, and check that the original bytes still exist at a known path.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:384` `completeness/public-output-contract` — In the catch of the third rename, both restore steps use `try?`. If the first restore fails, the new content stays at the destination and the original stays at the hidden `aside` path. The second restore then fails silently too. The function throws the original rename error, which does not say where the original file is now. This silently drops the side effect that a failed commit should leave behind: a clear report of where the user's file is. Check each restore result. If a restore fails, include the path of the file that is kept in the thrown AtomicWriteError, so the caller can recover it. Add a test where the restore is forced to fail, and assert that the error names the kept path.
- [x] `Tests/FoundationModelsMultitoolTests/AtomicWriterTests.swift:176` `reuse/reuse` — The new test helper `permissions(of:)` reimplements the permission-bit read that `TestSupport.permissionBits` already provides. Two helpers that read the same attribute drift apart, and a fix to one is missed in the other. The new helper differs only in taking a URL and throwing, which is a small parameter difference that the existing helper could take instead. Call `TestSupport.permissionBits(target.path)` in place of `Self.permissions(of: target)`, and delete the new helper. If the throwing behaviour is needed for the `expect` lines, extend `TestSupport.permissionBits` with a throwing overload or parameterize it, rather than adding a second copy.

## Review Findings (2026-12-06 14:32)

> Scope: `review sha 09ea69d1..a2de68ed` — reviewed the diffs only — lines this change added or modified. 8 file(s) reviewed, 0 not reviewed. The engine gave 2 findings.

> Five tool rules of `code-hygiene` (`disallowed-constructs-swift`, `function-length-swift`, `idioms-swift`, `magic-numbers-swift`, `missing-docs-swift`) found no `FileTransaction.swift` and no `FileTransactionTests.swift` in the main checkout. The scripts of these rules were run by hand on the 8 files in the worktree: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:822` `completeness/public-output-contract` — The guard that picks the failure message is wrong when the undo succeeds but a failed step left a file behind. If `applied.undo()` returns nil (every step undone) and `failed.leftFiles` is not empty, the guard passes and `Messages.undoFailure` is returned. That message says "A part of the patch stays on disk, because the undo of the patch failed." The undo did not fail, so the wording is false and misleads the caller about the cause. The `undone` message ("No files were changed.") is also not used, although the leftover file means files did change. Separate the two conditions. Use `undone` only when the undo succeeded and no file was left. Use an undo-failure message only when `undoLeftFiles != nil`. When the undo succeeded but `failed.leftFiles` is not empty, emit a message that says the patch failed, the undo ran, and the named file stays (for example, the step message plus `leftFiles.map(\.message)`), and carry the committed outcomes. Add a test where a commit step fails, leaves a new file that cannot be removed, and the undo succeeds, then assert the message does not claim the undo failed.
- [x] `Tests/FoundationModelsMultitoolTests/FileTransactionTests.swift:114` `reuse/reuse` — theUndoOfAReplaceKeepsTheFileOfAnotherWriter repeats the skeleton of the existing theUndoOfARemoveKeepsTheFileOfAnotherWriter (fixture, volume transaction, one staged step, other writer takes the path, undoLast throws DestinationExistsError, then asserts the other writer's bytes and the kept original). Only the staging step and the expected content differ. A near-match the author could extend is a parallel copy that diverges, so future changes to the undo-conflict assertions must be made in both places. Parameterize the shared scenario, for example one test that takes the staging step (remove, replace, new file) as an argument and runs the common assertions once. If the three tests are kept separate for readability, state that choice in a comment. Verify by reading the file first, because this finding is judged from the block shown and the probe rows, not from a full read of the file.

## Review Findings (2026-12-06 15:07)

> Scope: `review sha 22619e1d..cc699ad5` — reviewed the diffs only — lines this change added or modified. 5 file(s) reviewed, 1 not reviewed (`docs/GUIDE.md`: no validator matches this file; it was read by hand). The engine gave 2 findings. The two findings are about the same lines, from two rules.

> Five tool rules of `code-hygiene` (`disallowed-constructs-swift`, `function-length-swift`, `idioms-swift`, `magic-numbers-swift`, `missing-docs-swift`) found no `FileTransactionTests.swift` in the main checkout. The scripts of these rules were run by hand on the 5 Swift files in the fixed copy of cc699ad5: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:1204` `duplication/duplication` — The added `undone(after:leftFiles:)` repeats the message-building body of the existing `undoFailure(after:leftFiles:)`. Both build the same array and join it with the same expression. They differ only in the first sentence. Two copies of this logic can drift apart, so a later fix to one message format may miss the other. Extract one private helper, for example `static func joined(lead: String, leftFiles: [AtomicWriter.LeftFile], cause: String) -> String`, that holds the shared join. Have `undone(after:leftFiles:)` call it with its own lead sentence. Changing `undoFailure` to call the same helper is a separate edit to pre-existing code, so it can be a follow-up task.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:1204` `reuse/reuse` — The new `Messages.undone(after:leftFiles:)` reimplements the body of the existing `Messages.undoFailure(after:leftFiles:)` (line 1215). Both build the message as a prefix sentence, then `leftFiles.map(\.message)`, then `cause`, joined with a space. Only the prefix sentence differs. Two copies of the same join and ordering rule can drift apart, and a later fix to one will be missed in the other. This is a near-match that should have been generalized, with the prefix passed in as a parameter. Add a private helper, for example `static func withLeftFiles(_ prefix: String, cause: String, leftFiles: [AtomicWriter.LeftFile]) -> String`, that holds the shared join. Have `undone(after:leftFiles:)` and `undoFailure(after:leftFiles:)` each call it with their own prefix sentence.

#tool-consistency