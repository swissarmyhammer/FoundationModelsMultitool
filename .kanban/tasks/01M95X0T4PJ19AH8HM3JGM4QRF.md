---
comments:
- actor: claude-code
  id: 01m962x3y3sba0sxf69avc95c1
  text: |-
    Progress, not a step record. Corrected after the first RED run: the earlier text said that `makeDirectory` gives a change. That was wrong.
    - Found in the code: the viewer is already in `FilesGraphContext`, and all six mutations already use one guard (`FilesGraphResolver.write(in:_:)`). The guard throws a local error in place of `GraphQLToolkitError.externalClientReadOnly`.
    - Found in the code: two mutations that run at the same time can give one change together, because the writes and the reads of the tree are not in one line.
    - Found by the first RED run: `makeDirectory` gives no change in `changes(after:)`, because the tree shows only a folder that holds a file. The coordinator decided that the tree shows an empty folder. A hidden folder, a folder that git ignores and a folder that a host pattern excludes stay out of the tree.
    - `makeDirectory` records nothing in the change journal, because a journal change is a change of a file.
    - In the work tree: the new tests in FilesGraphMutationTests.swift and FilesGraphTests.swift, and two helpers in FilesGraphChangesTests.swift that are no longer private.
    - Not in the work tree yet: the production change. It is the patch /private/tmp/claude-501/s/081243763839/scratchpad/impl.full.patch. Apply it after the new tests fail (RED). It replaces impl.patch.
    - The local pins are updated. The build passes with Router 7d6f637 and Extras 5292621.
  timestamp: 2026-12-06T16:27:29.603288+00:00
- actor: claude-code
  id: 01m96680h002cfnfyqrtcpn0e3
  text: |-
    ### implement — changed
    - evidence: `swift test` one full run, exit 0: 3474 tests in 295 suites passed. The new tests failed first (RED, 15 issues), then passed: 64 tests in FilesGraphMutationTests and FilesGraphTests.
    - The viewer was already in `FilesGraphContext`, from the earlier work.
    - The one guard of all the mutations now throws `GraphQLToolkitError.externalClientReadOnly`. The local error is gone. A read-only session gives `FILE_READ_ONLY`.
    - The change feed runs each write and its read of the tree in one line, so each write gives one change, also when mutations run at the same time.
    - The file tree shows an empty folder, so a new folder and the remove of an empty folder each give one change. A hidden folder, a folder that git ignores and a folder that a host pattern excludes stay out of the tree.
    - A write to a path that is not in the tree gives no change in `changes(after:)`. `makeDirectory` records nothing in the change journal, because a journal change is a change of a file.
    - The tests use `makeDirectory` and the other five mutations. The name `addFolder` is in ^1yzgwrs.
    - files: FilesGraph.swift, FilesGraphMutations.swift, FilesGraphChanges.swift, FilesGraphTree.swift, FileWalker.swift, LibGit2ListedFiles.swift, FilesGraphMutationTests.swift, FilesGraphTests.swift, FilesGraphChangesTests.swift, docs/GUIDE.md
    - next: review
  timestamp: 2026-12-06T17:25:52.288075+00:00
- actor: claude-code
  id: 01m966x71kx0f6h3tchmstt928
  text: |-
    ### review — findings
    - evidence: `review sha 972681ed~1..972681ed` — engine: 0 findings, 1 refuted, 7 attempted, 0 failed. Comparison with the card: 1 finding — Sources/FoundationModelsMultitool/Capabilities/Files/FileWalker.swift:307
    - The finding comes from a read of the code. No build and no test ran in this step.
    - The guard, the shared error, `FILE_READ_ONLY`, the change journal and the one line of the writes agree with the card and the contract.
    - next: implement the open item of the Review Findings of 2026-12-06 11:26, then review again
  timestamp: 2026-12-06T17:37:27.091552+00:00
- actor: claude-code
  id: 01m966xm9a7922xqaq3661651x
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 10 files
    - test: green — swift test, 3474 tests in 295 suites passed
    - commit: 972681ed
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/FileWalker.swift:307
  timestamp: 2026-12-06T17:37:40.650054+00:00
- actor: claude-code
  id: 01m9678eykq2s6w9gq7nhgcx0h
  text: |-
    ### implement — changed
    - evidence: `swift test` one full run, exit 0: 3479 tests in 295 suites passed. The new tests failed first (RED), then passed: 69 tests in FilesGraphMutationTests and FilesGraphTests.
    - The finding is corrected at its cause. `FileWalker.emptyFolders(under:excluding:)` is now `FileWalker.folders(under:excluding:)`. It gives each folder that no rule excludes, whatever the folder holds. Thus a folder goes out of the tree only when it goes away or when a rule excludes it.
    - A folder in a package stays part of the package. The folder of another repository in the repository is in the tree, and the folders in it are not.
    - Tests: an ignored file, a file and a folder that a host pattern excludes, an ignored folder, and a symbolic link in an empty folder each give no change. `makeDirectory` of `Sources/build` with `parents`, where git ignores `build/`, gives `added: ["Sources"]`. `filesSkipsTheIgnoredEmptyFolders` now expects `Sources`.
    - Found: the `delete` verb refuses a file that a host pattern excludes, but `write` accepts it. Thus the test removes the items on the disk.
    - files: FileWalker.swift, FilesGraphTree.swift, LibGit2ListedFiles.swift, FilesGraphMutationTests.swift, FilesGraphTests.swift, docs/GUIDE.md
    - next: review
  timestamp: 2026-12-06T17:43:35.635310+00:00
- actor: claude-code
  id: 01m967r9tdmrveatbe451nkn7d
  text: |-
    ### review — findings
    - evidence: `review sha e9ddc866~1..e9ddc866` — engine: 0 findings, 2 refuted, 7 attempted, 0 failed. Check by hand: 1 finding — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:76
    - The item of 2026-12-06 11:26 (FileWalker.swift:307) is confirmed as corrected at its cause. The tree gives each folder that no rule excludes, whatever it holds.
    - The new finding comes from a read of the code. A small separate program confirmed that `Dictionary(uniqueKeysWithValues:)` stops the process on a duplicate key. The race itself was not reproduced. No `swift build` and no `swift test` ran in this step.
    - next: implement the open item of the Review Findings of 2026-12-06 11:48, then review again
  timestamp: 2026-12-06T17:52:14.669063+00:00
- actor: claude-code
  id: 01m967rs5xb1wwzsbdf7aqd1bn
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 6 files
    - test: green — swift test, 3479 tests in 295 suites passed
    - commit: e9ddc866
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:76 (the finding of iteration 1 is corrected)
  timestamp: 2026-12-06T17:52:30.397771+00:00
- actor: claude-code
  id: 01m968eevz46jfdak3fbmedh9y
  text: |-
    ### implement — changed
    - evidence: `swift test` one full run, exit 0: 3482 tests in 295 suites passed. Two new tests failed first with an expectation (RED), then passed: 79 tests in FilesGraphMutationTests, FilesGraphTests and FilesGraphChangesTests.
    - The finding is corrected at its cause. The pure function `FilesGraphTree.joined(leaves:folders:)` joins the list of the files and the later walk of the folders. Each path is in the result one time. A path that is in the two sets is a folder.
    - The same gap in the list alone: the list tests each path one after the other, so it can give `config` and `config/a.txt`. `config` is then a folder.
    - A path that changes from a folder to a file after the list stays a folder with its files until the next read. The walk cannot tell that the folder went away, because git can ignore a folder that holds a tracked file.
    - `FilesGraphTreeState.read()` no longer uses `uniqueKeysWithValues`. The two other uses in Capabilities/Files have fixed tables as keys, and not paths of the disk.
    - files: FilesGraphTree.swift, FilesGraphChanges.swift, FilesGraphTests.swift
    - next: review
  timestamp: 2026-12-06T18:04:20.735291+00:00
- actor: claude-code
  id: 01m968ykd90dvc6jebeg2j9015
  text: |-
    ### implement — changed
    - evidence: A folder whose name differs only in the letter case between the git index and the disk is in the file tree one time, with the name of the index. `FilesGraphTree.namedAsListed` gives each walked folder the name of the list, at each level of the path, also for an empty folder and a package. `FilesGraphTree.isSameFolder` compares the device and the file number, only for names that are equal without the letter case. The ids of the files did not change.
    - evidence: The composed and decomposed text forms had the same problem: the bytes of the folder id were not the start of the bytes of the file id. The same function corrects it.
    - evidence: Without the fix: 4 of the new tests failed (86 tests in the filter), and the test of the text form failed after a correction of its setup. With the fix: the filter passed with 86 tests in 3 suites, and the full `swift test` passed with 3489 tests in 295 suites.
    - evidence: Files: Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift, Tests/FoundationModelsMultitoolTests/FilesGraphTests.swift, docs/GUIDE.md.
    - open: The list of the files can itself hold two names of one folder: a tracked `docs/a.txt` and a new, untracked `Docs/b.txt`. Then the tree has `docs` and `Docs`, the same as before this task. One folder there needs a change of the id of a file, and the order for this work does not permit that.
    - next: review
  timestamp: 2026-12-06T18:13:09.673900+00:00
- actor: claude-code
  id: 01m969bbhdjmd42k1ggp3yn06e
  text: |-
    ### review — findings
    - evidence: `review sha e9ddc866..07bc4a6a` — engine: 1 finding, 1 confirmed, 0 refuted, 7 attempted, 0 failed — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:71 (`swift/immutability`). Check by hand: 0 findings.
    - The item of 2026-12-06 11:48 (FilesGraphTree.swift:76) is confirmed as corrected at its cause. `joined(leaves:folders:)` gives each path one time, and `FilesGraphTreeState.read()` does not stop the process on a duplicate path.
    - The folder names agree with the order for this work: one folder on the disk has the name from the list of the files, and two different folders both stay.
    - Seen, and not recorded as a finding, because the order says that the name comes from the list of the files: when the index has `docs/a.txt` and the disk has `Docs`, the remove of the last listed file in the folder changes the id of the folder from `docs` to `Docs`. The feed gives this as one change. This is from a read of the code, and not from a test.
    - No `swift build` and no `swift test` ran in this step.
    - next: implement the open item of the Review Findings of 2026-12-06 12:16 and obey the note below it, then review again
  timestamp: 2026-12-06T18:20:07.597481+00:00
- actor: claude-code
  id: 01m969c1m9mbk8pa38xfr5y261
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — 4 files
    - test: green — swift test, 3489 tests in 295 suites passed
    - commit: 865371a5, 07bc4a6a
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:71 (the findings of iterations 1 and 2 are corrected)
  timestamp: 2026-12-06T18:20:30.217937+00:00
- actor: claude-code
  id: 01m969sv9e6vym86v3zk4s80gy
  text: |-
    ### implement — changed
    - evidence: The finding of 2026-12-06 12:16 is corrected. `FilesGraphTree.items` makes the leaves and the folders with expressions and no loop. The folders are each folder for which `package(at:)` gives `nil`. `FilesGraphTree.namedAsListed` had the same pattern (`var names`), and it is now a `reduce(into:)`. No behavior changed.
    - evidence: The existing test "files gives a package and not a folder in it" shows that a folder in a package stays out of the tree, so no new test was necessary.
    - evidence: `docs/GUIDE.md` now tells that the name of a folder comes from the list of the files while the list has a file in the folder, and else from the disk.
    - evidence: The filter passed with 86 tests in 3 suites. The full `swift test` passed with 3493 tests in 295 suites.
    - next: review
  timestamp: 2026-12-06T18:28:02.478258+00:00
- actor: claude-code
  id: 01m96a118r3wxz0tj121jdvc2z
  text: |-
    ### review — clean
    - evidence: `review sha 61fe9c49~1..61fe9c49` — engine: 0 findings, 0 confirmed, 0 refuted, 7 attempted, 0 failed. Check by hand: 0 findings. Each earlier item is checked.
    - The item of 2026-12-06 12:16 (FilesGraphTree.swift:71) is confirmed as corrected at its cause. `items` makes the two sets from expressions, and `namedAsListed` has no `var` accumulator.
    - From a read of the code, the behavior did not change. A folder is in the tree only when `package(at:)` gives `nil`, so a folder in a package stays out of the tree. The test `filesGivesNoFolderOfAPackage` examines this with `Guide.rtfd/Images/Large`.
    - No validator matches `docs/GUIDE.md`. It was compared with the code by hand, and the new text agrees with `namedAsListed`.
    - No `swift build` and no `swift test` ran in this step.
    - next: none, the task goes to done
  timestamp: 2026-12-06T18:31:57.976300+00:00
- actor: claude-code
  id: 01m96a1g03zjh9nga2r0542dtn
  text: |-
    ### finish iteration 4 — clean
    - implement: changed — 2 files
    - test: green — swift test, 3493 tests in 295 suites passed
    - commit: 61fe9c49
    - review: clean
  timestamp: 2026-12-06T18:32:13.059405+00:00
position_column: done
position_ordinal: ffffffffb680
title: The write guard of the `files` endpoint
---
The `files` endpoint is read-only today. Each mutation uses the one `FileContext` and the `PathGuard` of the verbs, so the endpoint and `tools.files` obey the same limits. A file has no `layer`, no `enabled` and no diagnostics.

- [x] Give the viewer to `FilesGraphContext`. Today `FilesGraph.execute` drops it.
- [x] One guard for each mutation: it refuses a viewer with the trust `external` with `EXTERNAL_CLIENT_READ_ONLY`, and it refuses each write when the session is `readOnly`.
- [x] Each write of the endpoint goes to the change journal of the session and gives one change in `changes(after:)`.
- [x] Tests with one small mutation, for example `addFolder`.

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

## Review Findings (2026-12-06 11:26)

> Scope: `review sha 972681ed~1..972681ed` — reviewed the diffs only — lines this change added or modified. 9 file(s) reviewed, 3 not reviewed. The engine gave 0 findings (7 attempted, 1 refuted, 0 failed). The finding below comes from the comparison of the change with the card.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 1 file(s) not reviewed by the engine — no validator matched:
> - `docs/GUIDE.md` — no validator matches this file. It was compared with the code by hand.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FileWalker.swift:307` `card/each write gives one change` — An existing folder goes out of the tree when its first entry is an entry that the tree does not show. `emptyFolders(under:excluding:)` tests the raw entries of the folder (`visible.isEmpty`), and not the entries that the tree shows. Example: git ignores `*.log`, and the tree shows the empty folder `Logs`. `addFile` writes `Logs/a.log`. The file listing does not give `Logs/a.log`, and `Logs` is no longer empty for the walk, so `changes(after:)` gives `removed: ["Logs"]`, but the folder is on the disk. The remove of `Logs/a.log` then gives `added: ["Logs"]`. The same occurs for a file or a folder that a host pattern excludes, for an ignored folder in the folder, and for a symbolic link. From the same cause, `makeDirectory` of `Sources/build` with `parents`, where git ignores `build/`, makes the new folder `Sources` that no rule excludes, and gives no change. This is also against the new text of `docs/GUIDE.md`: "`Query.files` gives each file and each folder, also an empty folder" and "A write to a path that `Query.files` does not give is no change there". Give each folder that the walk enters and that the rules do not exclude, whatever it holds, so that a folder goes out of the tree only when it goes away or when a rule excludes it. Keep the rule that a folder in a package is part of the package. Correct the test `filesSkipsTheIgnoredEmptyFolders`, which expects no `Sources`. Add tests: a write of an ignored file, and of a file that a host pattern excludes, into an empty folder gives no change.

## Review Findings (2026-12-06 11:48)

> Scope: `review sha e9ddc866~1..e9ddc866` — reviewed the diffs only — lines this change added or modified. 5 file(s) reviewed, 3 not reviewed. The engine gave 0 findings (7 attempted, 2 refuted, 0 failed). The finding below comes from the check of the correction by hand.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 1 file(s) not reviewed by the engine — no validator matched:
> - `docs/GUIDE.md` — no validator matches this file. It was compared with the code by hand.

> The item of 2026-12-06 11:26 is confirmed as corrected: the tree gives each folder that no rule excludes, whatever the folder holds.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:76` `card/each write gives one change` — A path that changes from a file to a folder during one read of the tree stops the process. `items(under:excluding:)` reads the files first (`FolderFiles.list`), and walks the folders after that (`FileWalker.folders`). Example: the list gives the file `config`. Then a checkout of a branch replaces it with the folder `config/`, which holds files. The walk then gives the folder `config`. The path is now in `leaves` and in `folders`, so `items` gives two items with the path `config`. `FilesGraphTreeState.read()` gives them to `Dictionary(uniqueKeysWithValues:)`, which stops the process with "Duplicate values for key". `Query.files` gives the same id two times. The watch starts a read while the disk changes, so the two can occur at the same time. Before this change, only a folder that was empty, or that held an empty folder, could cause this. Now each folder can. Make sure that `items` gives each path one time, whatever changes on the disk between the two reads: for example, when a path is in the two sets, keep the folder, because the walk of the folders is the later read. Add a test with a fixed order that gives the two reads a path that is a file in the first and a folder in the second. The test must not depend on the speed of the machine. #tool-consistency

## Review Findings (2026-12-06 12:16)

> Scope: `review sha e9ddc866..07bc4a6a` — reviewed the diffs only — lines this change added or modified. 3 file(s) reviewed, 3 not reviewed.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 1 file(s) not reviewed — no validator matched:
> - `docs/GUIDE.md` — no validator matches this file. It was compared with the code by hand.

> The item of 2026-12-06 11:48 is confirmed as corrected at its cause: `joined(leaves:folders:)` gives each path one time.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:71` `swift/immutability` — `readFolders` is a `var` accumulator that a `for` loop fills (lines 76-82) through a nested if/else. A reader must read the whole loop to learn the final set, and the rule asks for a `map`/`compactMap` build instead. Build the two sets from separate expressions, for example `let packageFolders = Set(namedFolders.compactMap { packages.package(at: $0) })` and `let plainFolders = Set(namedFolders).subtracting(packageFolders)`, then combine them with `readLeaves`. Remove the `var` accumulators. If `packages.package(at:)` mutates `packages`, first check that the two expressions can run in turn without a conflicting access.

> Note of the reviewer for the item above: do not copy the `subtracting` expression of the example. `package(at:)` gives the outer package for a folder in a package. For `demo.app` and `demo.app/Contents` it gives `demo.app` two times, so `subtracting` keeps `demo.app/Contents`, and the tree then shows a folder in the package. Make the set of the folders from each folder for which `package(at:)` gives `nil`.