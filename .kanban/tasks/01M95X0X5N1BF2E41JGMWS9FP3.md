---
comments:
- actor: claude-code
  id: 01m96a0hxqc2mxfw566ng1qj3a
  text: |-
    Research and decisions:
    - `patchFiles` came with a78f80c2. It already ran `tools.files.patch`, and one patch already gave one change.
    - The result of each file has `action` (`added`, `modified`, `deleted`, `moved`), `path` and `movedTo`: the names of the verb. No name is new. `path` and `movedTo` are now relative to the session folder, as in the other mutations, so a client can use them as the `id` of a file.
    - A path that the guard refuses gave `INVALID_FILE`, but the schema said `PATH_REFUSED`. It gives `PATH_REFUSED` now. Each other failure of a patch stays `INVALID_FILE` with the correction of the verb.
    - A disk failure after the first write left a part of the patch on the disk. The comments of the engine said that a rollback is not possible. It is possible: each replaced or removed file stays in a temporary name until the patch ends, and the undo renames it back (`FileTransaction`).
    - An add, and a move to a new path, are exclusive. An update of a file that another writer removes during the patch fails now; before, the patch made the file again.
    - Limits: a crash of the process during the writes can leave a part of the patch. If the undo itself fails, the correction says so and names the location of each original file, and the journal records the part that stays. A change that another writer makes to the content of an updated file, after the patch reads it and before the patch ends, can be lost, as before.
  timestamp: 2026-12-06T18:31:42.263658+00:00
- actor: claude-code
  id: 01m96a0mede1kj4qvk802g18fy
  text: |-
    ### implement — changed
    - evidence: commit 0b11672782b1d53586607c1f883b14dc0493f8d8 on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed, not merged). 13 files: AtomicWriter.swift, FileTransaction.swift (new), FilesGraphMutations.swift, Patch.swift, PatchEngine.swift, PatchParser.swift, AtomicWriterTests.swift, FileChangeSetTests.swift, FileTransactionTests.swift (new), FilesGraphMutationTests.swift, PatchEngineTests.swift, Goldens/files.graphql, docs/GUIDE.md. RED: 37 issues in 157 tests, each one because the behavior was not there. Full `swift test`: 3517 tests in 296 suites passed.
    - next: review, then merge.
  timestamp: 2026-12-06T18:31:44.845183+00:00
- actor: claude-code
  id: 01m96kb1faze04tc5xapq6vsmj
  text: |-
    ### review — findings
    - evidence: `review sha e32557b4..0b116727`: the engine gave 10 findings (14 tasks attempted, 0 failed, 5 refuted). 3 are open at a2de68ed: Sources/FoundationModelsMultitool/Capabilities/Files/FileTransaction.swift:144 (two rules) and Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:749.
    - corrected before this review, thus not recorded: the 7 findings of AtomicWriter.swift:267, :316, :322 and :323 of 0b116727. At a2de68ed, AtomicWriter.swift:428-431 and :442-456 report a new file that cannot be removed, and AtomicWriter.swift:548-568 and :582-592 report the location of an original file that cannot go back.
    - facts for the implementer: (1) Tests in PatchEngineTests.swift and FileChangeSetTests.swift make the undo fail on purpose, with `beforeUndo`. An `assertionFailure` in `Applied.undo()` stops the test process in a debug build. If the rule and these tests cannot both stay, that is a conflict for a person to decide. (2) `MultitoolTelemetry.errorMetadata(of:)` says that a log record never holds the description of an error, because it can carry content of the user. The text of the findings asks for the description and the path in the log.
    - acceptance points: the code agrees with each of the four points, and with the current `catalog-contract.md`, which has no rule for `patchFiles`. A patch that fails can leave an empty new parent folder, because the stage makes it; the card speaks only of files.
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the changed Swift files of a2de68ed. I ran no build and no test of my own.
    - next: implement the 3 findings, then review again.
  timestamp: 2026-12-06T21:14:43.050569+00:00
- actor: claude-code
  id: 01m96kc0vr5mk3rz2k6tcqqt58
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — patchFiles in the files endpoint
    - test: green — swift test, 3517 tests passed
    - commit: 0b116727
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/FileTransaction.swift:144 (completeness/public-output-contract), FileTransaction.swift:144 (swift/preconditions), Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:749 (swift/preconditions) (lines of a2de68ed)
  timestamp: 2026-12-06T21:15:15.192238+00:00
- actor: claude-code
  id: 01m96m74a4qmsnvdaqbnyrm1ph
  text: |-
    ### implement — changed
    - evidence: commit 5fc78408a7a8f00177b5b39da60a51de3b6ea5ce on top of d6e95d2c, on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed). 14 files: AtomicWriter.swift, Edit.swift, FileTransaction.swift, FilesGraphMutations.swift, Patch.swift, PatchEngine.swift, MultitoolTelemetry.swift, six test files, docs/GUIDE.md. RED: 17 issues in 161 tests, with the new behavior off. GREEN, filtered run of the files suites: exit code 0, 730 tests in 96 suites passed, 0 compiler warnings. The full run waits for the merge of the branches.
    - An applied patch that cannot delete an old file stays `applied`. The verb names the hidden copy in `note`, the name that the results of `read` and `edit` have. `patchFiles` gives the same text with relative paths in `extensions.warnings`, the form of the GraphQL toolkit, so the schema has no new field.
    - The same cause was also in these places, and it is corrected: the temporary file of a write or a staged patch that cannot be removed, the cause of a failed stage, commit or removal of a patch, and the cause of a failed undo of an exchange.
    - `AtomicWriter.decodedText(at:)` keeps its `try?`. It is a documented best-effort read of the old text for the change set, before the write, and it changes nothing on the disk.
    - No test covers a staged temporary file that cannot be removed after a failed stage, and the same text in the correction of `edit`: the two calls have no file system steps that a test can replace.
    - next: review.
  timestamp: 2026-12-06T21:30:03.460634+00:00
- actor: claude-code
  id: 01m96mx8z3ww6p5yjfea5fgba1
  text: |-
    ### review — findings
    - evidence: `review sha d6e95d2c..5fc78408`: the engine gave 4 findings (14 tasks attempted, 0 failed, 4 refuted). The check by hand gave 4 more. Open: AtomicWriter.swift:191, AtomicWriter.swift:234, AtomicWriter.swift:888, Edit.swift:368 (two rules), FileTransaction.swift:106, FilesGraphMutations.swift:326, PatchEngine.swift:807 (lines of 5fc78408).
    - the 3 findings of the first review are corrected. `finish()` gives each file that it cannot delete, and the caller gets the path in `note` or in `extensions.warnings`. A failed undo gives its cause and the paths in the correction, and the log gets a record with no path and no description. The two decisions of the coordinator are obeyed.
    - the new field `note` is optional, and it is absent when no file stays. The other fields of the result did not change, and the GraphQL schema has no new field. Thus it does not break an old caller.
    - the paths of `patchFiles`: `extensions.warnings` gives relative paths. The message of `INVALID_FILE` gives absolute paths, with the new cause too. This is the finding at FilesGraphMutations.swift:326.
    - fact for the implementer: `Write.writeFailureMessage` (Write.swift:125, not changed by this commit) has one more copy of the join of the two findings at Edit.swift:368. `write` and `edit` give the left files to the caller, but not the cause (`writeFailureReason`).
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the 13 changed Swift files of 5fc78408. I ran no build and no test of my own.
    - next: implement the 8 findings, then review again.
  timestamp: 2026-12-06T21:42:09.123171+00:00
- actor: claude-code
  id: 01m96p04q9x6zqrtq5y2gxd5wj
  text: |-
    ### implement — changed
    - evidence: commit c363b6cd5df4bb4b7afced44c1c6abfc568b0b95 on top of 5fc78408, on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed). 25 files. RED: 36 issues in 155 tests. GREEN, filtered run of the files suites: exit code 0, 838 tests in 102 suites passed, 0 compiler warnings. No full run.
    - One model of a failure: `AtomicWriteError` keeps the operation, the location, the cause and the left files. `PathCorrective` makes the text. `write` and `edit` now give the cause.
    - The path form is in `PathGuard.pathForm`. The resolver of the `files` endpoint makes its `FileContext` with the relative form, so the corrections of each verb and each refusal of the guard have it, also `glob` and `grep`. Other roots of the session keep absolute paths, as before.
    - Two texts still repeat the input of the client as it is: the id in `NOT_FOUND`, and a parse error of a patch envelope.
    - The test of the failed stage passed in the RED run, because the behavior was there and only the test was missing.
    - The other implementer of `edit`: `Edit.call` has one new local, `shownPath`, and the failure text of `Edit.commit` is new.
    - next: review.
  timestamp: 2026-12-06T22:01:11.657569+00:00
- actor: claude-code
  id: 01m96p1yxtrrgfyv46zd1vsnre
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 14 files
    - test: green — the files suites, 730 tests in 96 suites passed
    - commit: 5fc78408
    - review: findings — AtomicWriter.swift:234, AtomicWriter.swift:888, Edit.swift:368 (two rules), FilesGraphMutations.swift:326, AtomicWriter.swift:191, FileTransaction.swift:106, PatchEngine.swift:807 (all in Sources/FoundationModelsMultitool/Capabilities/Files/; all are new)
    - note: a concurrent write of the card removed the first copy of this comment, so this is a second copy. All eight findings are corrected in c363b6cd.
  timestamp: 2026-12-06T22:02:11.258844+00:00
- actor: claude-code
  id: 01m96q29y751baa2cdn08we3xp
  text: |-
    ### review — findings
    - evidence: `review sha 5fc78408..c363b6cd`: the engine gave 2 findings (21 tasks attempted, 0 failed, 2 refuted). The check by hand gave 2 more. Open: PatchEngine.swift:901, TestSupport.swift:217, docs/GUIDE.md:140, PathCorrective.swift:51 (lines of c363b6cd).
    - the 8 findings of the second review are corrected. There is one `unlink` call, one text for `could not <operation>`, and one join of the left files. `DestinationExistsError` keeps its type and its left files. The check before a removal says `could not remove`. The two tests that were missing are there. The finding at PatchEngine.swift:901 is a remaining copy of the cause text, not of the join.
    - the messages of the model verbs: no information is lost. The path form is `absolute`, which gives each path as before. `write` and `edit` now also give the cause.
    - the messages of the endpoint: each refusal of the guard, each correction of a verb, each cause and each left file uses the relative form. The only text that can still have the path of the session folder, other than the accepted ones, is `GIT_FAILED`. Its code is older than this commit, but the new text of the guide is not true for it.
    - the two decisions of the coordinator are obeyed: there is no `assertionFailure` for a disk failure, and a log record has only the type and the code of the error.
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the 24 changed Swift files of c363b6cd. I ran no build and no test of my own.
    - next: implement the 4 findings, then review again.
  timestamp: 2026-12-06T22:19:51.111239+00:00
- actor: claude-code
  id: 01m96q39k2rh4bxcqyegcn3j6m
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — 25 files
    - test: green — the files suites, 838 tests in 102 suites passed; the merged code: swift test, 3633 tests in 305 suites passed
    - commit: c363b6cd (on main with 76c4ab64)
    - review: findings — PatchEngine.swift:901, TestSupport.swift:217, docs/GUIDE.md:140 (with FilesGraphDiffs.swift:112 and :120), PathCorrective.swift:51 (lines of c363b6cd; all are new; the eight findings of iteration 2 are corrected)
  timestamp: 2026-12-06T22:20:23.522619+00:00
- actor: claude-code
  id: 01m96qnsrfncan74zwzahe0hfp
  text: |-
    ### implement — changed
    - evidence: commit 5e443eb8 on the branch worktree-agent-a5a5db474fc7042ec, 14 files. Full `swift test` on that commit: 3635 tests in 305 suites passed, exit 0.
    - `GIT_FAILED`: a run gave the two leaks, with a `.git/index` and with an object of HEAD that have no read permission. The message now has what libgit2 cannot read and the code of libgit2, and no text of libgit2. A text replace of the session folder is not sufficient: the text can also have the path of a repository above the session folder.
    - The same cause in the `snapshots` endpoint: an error that is not a store error gave `INTERNAL` with the text of libgit2. The message now has only the type of the error. The code does not change.
    - `PathCorrective.writeFailureText` is the one text of a failed write with no left files. `TestSupport.setFlag` is the one wrapper of chflags. The seven places of the documentation have the new name.
    - next: review
  timestamp: 2026-12-06T22:30:29.903501+00:00
- actor: claude-code
  id: 01m96sqwb0nqyy7dfgjsryh51x
  text: |-
    ### review — findings
    - evidence: the check by hand of `76c4ab64..5e443eb8` gave 1 finding: Sources/FoundationModelsMultitool/Capabilities/Snapshots/SnapshotsGraphSchema.swift:267 (with :297).
    - the engine part is not done yet. The one call of `review sha 76c4ab64..5e443eb8` ended in the queue of the server after 1800 seconds, with no result. The coordinator tells the reviewer when the queue is empty, and then the op runs one time.
    - the 4 findings of the third review are corrected. `PathCorrective.writeFailureText` is the one text, and the two places of PatchEngine.swift and `writeFailureMessage` use it. `TestSupport.setFlag` is the one wrapper of chflags. `GIT_FAILED` has no text of libgit2 at its two places, with a test for each part and each query. The old name of `pathErrorMessage` is in no source, test or document.
    - decision on `GIT_FAILED`: agreed. The message names the part and the code of libgit2, and the path in it is relative to the session folder. `tools.git.status` still gives the full text.
    - decision on `INTERNAL` in the `snapshots` endpoint: agreed, with one result to know. The endpoint gives no code, and it writes no log record. For `rollbackTimeline` and `checkpoints`, the verbs of `tools.snapshots` still give the text of an error to the model. For `Checkpoint.changes` there is no such verb, so the cause of a failure is in no place.
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the 14 changed Swift files of 5e443eb8. I ran no build and no test of my own.
    - next: implement the finding, and run the engine part.
  timestamp: 2026-12-06T23:06:35.232366+00:00
- actor: claude-code
  id: 01m96srr7mkxaz1bvt3qgb50z9
  text: |-
    ### finish iteration 4 — findings
    - implement: changed — 14 files
    - test: green — swift test on 5e443eb8, 3635 tests in 305 suites passed
    - commit: 5e443eb8 (on main with d077d012)
    - review: findings — by hand: SnapshotsGraphSchema.swift:267 (with :297), a missing test. The four findings of iteration 3 are corrected. The engine part was not done, because its call ended in the queue. The next review runs the engine on 76c4ab64..5e443eb8 and on the correction.
  timestamp: 2026-12-06T23:07:03.796028+00:00
- actor: claude-code
  id: 01m96v2dzaqchjm1crzejaqgcb
  text: |-
    ### implement — changed
    - evidence: 702a2409 on the branch snapshots-internal-tests, SnapshotsGraphTests.swift. The proof: with the two `catch` blocks changed back, the two new tests fail, and each message has the path. With the correct source, the snapshots suites pass: 92 tests in 4 suites.
    - the full run: 3681 tests in 306 suites, 1 test failed (2 issues): the FSEvents test of FilesGraphChangesTests. This commit does not touch it, and another agent corrects it.
    - next: review.
  timestamp: 2026-12-06T23:29:49.546587+00:00
- actor: claude-code
  id: 01m96v9ppse4yj1rwwdn0k6xj5
  text: |-
    ### The engine result of iteration 4 (2026-12-06)
    The server completed the run on 76c4ab64..5e443eb8 after the client ended its call. The source is the server log, .sah/mcp.12081.log, 23:14:14 UTC: 14 tasks attempted, 0 failed, 0 skipped, 1 finding confirmed, 0 refuted. The finding: FilesGraphDiffsTests.swift:165, the property `name` of `UnreadablePart` returns a phrase and not a name; rename it to `subject`. The correction goes on the branch snapshots-internal-tests.
  timestamp: 2026-12-06T23:33:47.865483+00:00
- actor: claude-code
  id: 01m96xxqt6xjfxb0yk14s1m90c
  text: |-
    ### review — clean (only the part by hand)
    - evidence: the check by hand of `702a2409~1..702a2409` and `69dd956f~1..69dd956f` gave 0 findings. Each earlier finding in the description is checked.
    - the missing tests are there. `checkpoints` goes through the `catch` of `timeline(of:context:)`, and `rollbackTimeline` goes through its own `catch`. Each test checks that the one code is `INTERNAL`, and that the message has no name of the work folder or of the store folder. `checkpoint` uses the same function as `checkpoints`. The third user of `codedFailure`, `Checkpoint.changes`, had its tests before.
    - the two tests can fail: the implementer changed the two `catch` blocks back, and the two tests failed with the path in the message. I did not do that run again.
    - `UnreadablePart.name` is now `subject`, and its one use has the new name.
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the 2 changed Swift files. I ran no build and no test.
    - open: the engine part on 702a2409 and on 69dd956f. The engine part on `76c4ab64..5e443eb8` is done.
    - next: run the engine on the two commits. The card stays in review until then.
  timestamp: 2026-12-07T00:19:41.510836+00:00
- actor: claude-code
  id: 01m96yad6d3kxy71q9qjzhmqvv
  text: |-
    ### review — clean
    - evidence: `review sha 89e1803f..605de58b`, which has 702a2409 and 69dd956f: 0 findings (7 tasks attempted, 0 failed, 0 skipped, 4 refuted). The check by hand of the two commits gave 0 findings.
    - the engine parts are complete: 0b116727, 5fc78408, c363b6cd and 5e443eb8 have their runs on this card, and this run is for the last two commits. Each earlier finding is checked.
    - next: none. The card goes to done.
  timestamp: 2026-12-07T00:26:36.621553+00:00
- actor: claude-code
  id: 01m96ybnncvn4sh65hmsybf0dt
  text: |-
    ### finish iteration 5 — clean
    - implement: changed — 702a2409, 69dd956f
    - test: green — swift test on 01a37e65, 3700 tests in 309 suites passed
    - commit: 702a2409, 69dd956f, pushed with 605de58b
    - review: clean — by hand 0 findings; engine on 89e1803f..605de58b, 7 tasks, 0 failed, 0 skipped, 0 findings
  timestamp: 2026-12-07T00:27:18.060166+00:00
depends_on:
- 01M95X0T4PJ19AH8HM3JGM4QRF
position_column: done
position_ordinal: ffffffffbe80
title: '`patchFiles` in the `files` endpoint'
---
The `files` endpoint is read-only today. Each mutation uses the one `FileContext` and the `PathGuard` of the verbs, so the endpoint and `tools.files` obey the same limits. A file has no `layer`, no `enabled` and no diagnostics.

- [x] `patchFiles(input:)` does the work of `tools.files.patch`: one patch envelope for several files.
- [x] The answer gives each file that the patch changed, added or removed.
- [x] A patch that fails changes no file.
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

## Review Findings (2026-12-06 15:03)

> Scope: `review sha e32557b4..0b116727` — reviewed the diffs only — lines this change added or modified. 11 file(s) reviewed, 2 not reviewed by the engine (`Goldens/files.graphql` and `docs/GUIDE.md` have no validator; they were read by hand). The engine gave 10 findings. The later commit a2de68ed corrects 7 of them, so they are not here. The 3 items below are still open at a2de68ed, and the line numbers are those of a2de68ed.

> Five tool rules of `code-hygiene` (`disallowed-constructs-swift`, `function-length-swift`, `idioms-swift`, `magic-numbers-swift`, `missing-docs-swift`) found no `FileTransaction.swift` and no `FileTransactionTests.swift` in the main checkout. The scripts of these rules were run by hand on the changed Swift files of a2de68ed: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FileTransaction.swift:144` `completeness/public-output-contract` — In finish(), the deletion of each kept file uses try?. If a delete fails, the replaced or removed content stays in a hidden file in the user's folder, and no message reports it. The commit has already succeeded, so the caller reports a clean success. Make finish() able to report leftover files, for example by returning the paths that could not be removed, and have the patch result list them so the user can remove them. At least document in the patch result that hidden copies can remain. (State at a2de68ed: the `try?` is gone, and `AtomicWriter.removeTemporaryFile` writes a log record with no path. The patch result still reports a clean success, and no document tells that a hidden copy can remain.)
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FileTransaction.swift:144` `swift/preconditions` — `finish()` removes each kept file with `try?`. When a removal fails, a hidden temporary file stays in the folder, and no assertion or log records it. The silence hides a leftover file from everybody. Use `do`/`catch` here. On failure, call `assertionFailure` with the `keptAt` path and log the same text with the project logger in production. Keep going with the other kept files. (State at a2de68ed: the log record is there, at `AtomicWriter.swift:222`. The `assertionFailure` is not there.)
  - Decision of the coordinator: no `assertionFailure`. The rule swift/preconditions says that it "reads the condition the code did not expect — a lookup that should always find its key". A disk operation that fails is an expected condition, and the tests make it happen on purpose. The failure is a modeled result that the caller and the log get.
  - Decision of the coordinator: the log record has no path and no error description, as `MultitoolTelemetry.errorMetadata(of:)` documents. The path goes to the caller, in the result.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:749` `swift/preconditions` — `Applied.undo()` catches the error of a failed undo step and returns `false` with no assertion and no log. The real cause of the failed undo is lost. The caller sees only that part of the patch stays on disk. Bind the error in the `catch` and call `assertionFailure` with its description. Log the same description in production with the project logger, then return `false`. (State at a2de68ed: the `catch` returns the left files and not `false`, but the cause of the failed undo is still lost: there is no assertion and no log.)
  - Decision of the coordinator: no `assertionFailure`, for the same reason as the item above: a disk operation that fails is an expected condition, and the tests make it happen on purpose.
  - Decision of the coordinator: the log record has the type and the code of the error, with no path and no description. The cause and the paths go to the caller, in the correction.

## Review Findings (2026-12-06 15:30)

> Scope: `review sha d6e95d2c..5fc78408` — reviewed the diffs only — lines this change added or modified. 13 file(s) reviewed, 1 not reviewed by the engine (`docs/GUIDE.md` has no validator; it was read by hand). The engine gave 4 findings: the first 4 items. The last 4 items come from the check by hand that the coordinator asked for. The line numbers are those of 5fc78408.

> Five tool rules of `code-hygiene` (`disallowed-constructs-swift`, `function-length-swift`, `idioms-swift`, `magic-numbers-swift`, `missing-docs-swift`) found no `FileTransaction.swift` and no `FileTransactionTests.swift` in the main checkout. The scripts of these rules were run by hand on the 13 changed Swift files of 5fc78408: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:234` `reuse/reuse` — `removeTemporaryFile` calls `unlink` directly and handles `ENOENT` itself. The existing `unlinkFile(at:)` at line 630 already wraps `unlink` and throws `AtomicWriteError`. The new code is a parallel copy of that logic. Only the `ENOENT` tolerance differs. Extend `unlinkFile(at:)` with a parameter that tolerates a missing file, or add a non-throwing variant beside it. Then build `removeTemporaryFile` on that one `unlink` wrapper so the removal logic exists once.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:888` `reuse/reuse` — The new initializer `init(code:removing:)` copies the message format of the existing `init(code:replacing:)` at line 879. Both build `"could not <verb> <path>: <strerror>"`. The near-match was not generalized, so the wording of the two messages can drift apart. Give one private initializer a verb parameter, for example `init(code:, couldNot verb:, path:)`, and call it from both `init(code:replacing:)` and `init(code:removing:)`.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/Edit.swift:368` `duplication/duplication` — The line that joins a corrective message with the left-file sentences repeats the join that `AtomicWriteError.description` (AtomicWriter.swift) and `PatchEngine.Messages.joined` already perform: `([head] + leftFiles.map(...)).joined(separator: " ")`. Three copies of this join can drift, for example in separator or in how the paths are shown. Use one shared message builder that takes a lead sentence and the left files, and reuse it here. Alternatively, let the error carry the full message and return `corrective(error.description)` with the path sentence added inside the shared builder.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/Edit.swift:368` `reuse/reuse` — The new code joins a message with its left-file sentences using `([message] + error.leftFiles.map(\.message)).joined(separator: " ")`. `AtomicWriteError.description` and `PatchEngine.Messages.joined` already do this join. The message format is now kept in three places. Build the message through the existing error type, for example `AtomicWriteError(error, leaving: error.leftFiles).description`, or through `PathCorrective.pathErrorMessage` with the file sentences included. Do not keep a separate join in `Edit.commit`.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphMutations.swift:326` `check by hand: paths of the endpoint` — `shownPath` changes only the `note` of an applied patch. The correction of a patch that fails keeps absolute paths, and line 327 gives it to the client with no change, as the message of `INVALID_FILE`. This commit adds more absolute paths to that message: the cause in parentheses (`could not replace <absolute path>: ...`), the cause of a failed undo, and the location of each temporary file that stays. `updateFile` with edits has the same problem at line 269, with the new text of `Edit.swift:368`. An absolute path of the disk must not go to a client for a location in the session folder. Use the path form of the client for each path of a correction: the path of the step, the cause, and the left files. Add a test of `patchFiles` that fails on the disk and that checks that the message does not contain the path of the session folder. `aPatchThatFailsChangesNoFile` has such failures (`writeThatFails`, `deleteThatFails`), but it checks only the code.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/AtomicWriter.swift:191` `check by hand: contract of write` — When the rename is refused because a file is at the destination, and the temporary file cannot be removed, `failure(_:leaving:)` changes the `DestinationExistsError` into an `AtomicWriteError`. The documentation of `AtomicWriter.write` and of `Write.write` says that a `DestinationExistsError` comes when something is at the path and the rule refuses it. The `catch` of `Write.write` does not find that type now, so `addFile` gives `INVALID_FILE` and not `FILE_EXISTS`. The message of `Write.writeFailureMessage` has no cause, so the caller does not learn that a file is at the path. Before this commit, the type stayed. Keep the type of the error, for example with the left files in `DestinationExistsError`, and give the two facts to the caller. Add a test with the `steps` of `Write.write`.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FileTransaction.swift:106` `check by hand: cause of a failed removal` — The rename of `remove(_:)` now gives `could not remove`, but the check before it, `AtomicWriter.requireRegularFile(at:)`, still gives `could not replace`. The correction now shows this cause to the caller. When another writer removes the file before the step, the caller reads: `a file could not be removed: X (could not replace X: No such file or directory)`. The patch did not try to replace X. Give the check the operation of its caller, so that the cause says `could not remove` for a removal. Add a test.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:807` `check by hand: missing tests` — No test covers the temporary file that stays after a failed stage (`PatchEngine.swift:807`), and no test covers the same text in the correction of `edit` (`Edit.swift:368`). The two tests are possible, and they need no new seam. A folder with the flag `UF_APPEND` permits a new file, and it refuses the rename and the removal of that file with `Operation not permitted`. This was checked on this Mac with `chflags uappnd`. For `edit`: put the file in such a folder, then edit it; the rename fails, and the temporary file stays. For the stage: the first add goes into such a folder, and the second add goes into a folder with no write permission, as in `stageFailureLeavesDestinationsUntouchedAndNoTempFiles`. Remove the flag in a `defer`. Add the two tests.

## Review Findings (2026-12-06 16:02)

> Scope: `review sha 5fc78408..c363b6cd` — reviewed the diffs only — lines this change added or modified. 24 file(s) reviewed, 1 not reviewed by the engine (`docs/GUIDE.md` has no validator; it was read by hand). The engine gave 2 findings: the first 2 items. The last 2 items come from the check by hand that the coordinator asked for. The line numbers are those of c363b6cd.

> The five scripts of `code-hygiene` (`disallowed-constructs`, `function-length`, `idioms`, `magic-numbers`, `missing-docs`) were run by hand on the 24 changed Swift files of c363b6cd: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PatchEngine.swift:901` `reuse/reuse` — commitWrites builds a write-failure corrective by hand, composing pathErrorMessage(description:path:reason: error.writeFailureReason(shownPath:)). The same composition is written again in performRemovals (line 940), and it is the text that PathCorrective.writeFailureMessage builds before it appends the left files. The three sites can drift apart on the reason wording or the shape of the message. Those sites need the message without the left files, because they return the left files separately, so the existing writeFailureMessage cannot be called as it is. Add one helper, for example `PathCorrective.writeFailureText(description:path:error:shownPath:) -> String`, that returns `pathErrorMessage(description:path:reason: error.writeFailureReason(shownPath:))`. Have writeFailureMessage call it and then append the left files. Use it at the commitWrites and performRemovals sites, so the reason composition lives in one place.
- [x] `Tests/FoundationModelsMultitoolTests/TestSupport.swift:217` `reuse/reuse` — The new setAppendOnly helper repeats the chflags wrapper of the existing setImmutable helper (same body shape, same return check, same discardable attribute, same doc-comment pattern). It is a near-match that was copied rather than extended. A single flag-parameterized helper would keep one canonical chflags wrapper, so a later fix to the flag handling is made once. Generalize the existing helper, for example `static func setFlag(_ flag: UInt32, on path: String, to isSet: Bool) -> Bool`, and keep setImmutable and setAppendOnly as thin one-line callers. Alternatively, keep the two named helpers but have setAppendOnly call the shared flag helper so the chflags call exists in one place.
- [x] `docs/GUIDE.md:140` `check by hand: paths of the endpoint` — The new text says that the message of an error gives each path in the session folder relative to that folder. `GIT_FAILED` does not obey it. `FilesGraphDiffs.swift:112` and `FilesGraphDiffs.swift:120` give the text of libgit2 to the client with no change, and that text can have an absolute path. Example: when `.git/index` is there but cannot be opened, `git_index_read` of libgit2 gives `failed to read index: '<absolute path of the session folder>/.git/index' no longer exists`, and `Query.diffs` and `Query.diff` show it. This was found in the source of libgit2, not in a run. Give the reason of `GIT_FAILED` with no path of the session folder, at the two places. Add a test of `diffs` with a `.git/index` that has no read permission, and check that the code is `GIT_FAILED` and that the message does not contain the path of the session folder.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/PathCorrective.swift:51` `check by hand: old names in the documentation` — The function is now `pathErrorMessage(description:path:reason:)`, but the documentation still names `pathErrorMessage(description:path:)`, which is not there now. The symbol links do not resolve. The places are `PathCorrective.swift:15`, `PathCorrective.swift:22`, `Edit.swift:172`, `PatchEngine.swift:1185`, `Read.swift:332`, and in the tests `PathCorrectiveTests.swift:10` and `PatchEngineTests.swift:227`. Use the new name in each place.

## Review Findings (2026-12-06 17:05)

> Scope: `76c4ab64..5e443eb8`, the check by hand only. The engine part is not done yet: the one call of `review sha 76c4ab64..5e443eb8` ended in the queue of the server after 1800 seconds, and it gave no result. The line numbers are those of 5e443eb8.

> The five scripts of `code-hygiene` (`disallowed-constructs`, `function-length`, `idioms`, `magic-numbers`, `missing-docs`) were run by hand on the 14 changed Swift files of 5e443eb8: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Snapshots/SnapshotsGraphSchema.swift:267` `check by hand: missing tests` — The `catch` of `rollbackTimeline` (line 267) and the `catch` of `timeline(of:context:)` (line 297, for `checkpoints` and `checkpoint`) now hide the text of an error that is not a store error, but no test covers them. The two tests with such an error, `anotherDiffFailureGivesInternal` and `aLibGit2FailureGivesNoText`, throw it from the diff provider, so they cover only `Checkpoint.changes`. If one of the two `catch` blocks becomes `catch let error as SnapshotError` again, the text of libgit2 goes to the client again, and no test fails. Add a test of `checkpoints` and a test of `rollbackTimeline` in which the store gives an error of libgit2 or of the file system. Check that the code is `INTERNAL`, and that the message does not contain the path of the work folder or of the store folder. The `Fixture` has `storeDirectory` and `repository`, so a test can remove a permission of a file or a folder there, as `anUnreadableRepositoryGivesNoPathOfTheDisk` does, and put it back in a `defer`. This method was not tried in a run.
- [x] `Tests/FoundationModelsMultitoolTests/FilesGraphDiffsTests.swift:165` `naming-clarity` — The property `name` of `UnreadablePart` returns a phrase, such as "the status of the repository", and not the name of the part. Rename `name` to `subject`, which matches the `subject` parameter of `FilesGraphDiffReader.failure(_:reading:)`, and keep its doc comment. (The engine result of 5e443eb8, from the server log.)

#tool-consistency