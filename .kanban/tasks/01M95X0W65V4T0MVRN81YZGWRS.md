---
comments:
- actor: claude-code
  id: 01m968vrefpb1gcdadrqxsn0dc
  text: |-
    Research and decisions:
    - The endpoint has `removeFile`, `makeDirectory` and `removeDirectory` already, from a78f80c2 and 598103a0. This work renames the two folder fields, and the old names are aliases. origin/main has no mutation in the `files` endpoint, and a search of ACPAgent, ACPClient, TestudoApp, Kanban and Extras found no caller.
    - The input and payload types follow the field names, as the present types do: `AddFolderInput`, `RemoveFolderInput`, `AddFolderPayload`, `RemoveFolderPayload`.
    - `RemoveFilePayload` has `id` and `path`. `RemoveFolderPayload` has `id` and `path`, and it keeps `removed` and `filesRemoved` from the verb. `AddFolderPayload` keeps `path` and `created`. Rule 3 of the contract says that the target of an alias has the same result type, so a call with an old name can select the same fields.
    - `removeFolder` of a path where there is nothing gives `NOT_FOUND`, the code of the contract, as `removeFile` does. Before, it gave `INVALID_FILE`. For a symbolic link it gives the link, because the verb removes the link only. Before, it gave the target.
  timestamp: 2026-12-06T18:11:36.527795+00:00
- actor: claude-code
  id: 01m96925xwf3s1wshz3vafsm7g
  text: |-
    ### implement — changed
    - evidence: commit e32557b428a33e0e31ee71f02c6b0bc0a4ae491c on top of a8450849, on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed, not merged). 7 files: FilesGraph.swift, FilesGraphMutations.swift, FilesGraphSchema.swift, FilesGraphMutationTests.swift, FilesGraphTests.swift, Goldens/files.graphql, docs/GUIDE.md. RED: 27 issues in 110 tests, because the names and the fields were not there. GREEN: 110 tests passed. Full `swift test`: 3498 tests in 295 suites passed.
    - next: review, then merge.
  timestamp: 2026-12-06T18:15:06.940838+00:00
- actor: claude-code
  id: 01m96jvv3s2z2wx2b8jqhhdcd8
  text: |-
    ### review — findings
    - evidence: `review sha a8450849..e32557b4`: 1 confirmed, 1 refuted, 0 failed. The check against the contract gave 1 more. 2 findings, with the lines of a2de68ed: FilesGraphMutations.swift:120 (the item field of `RemoveFilePayload`) and FilesGraphMutations.swift:373 (`removeFolder` repeats `removeFile`). The five Swift rule scripts, by hand on the 5 Swift files at a2de68ed, gave no finding.
    - not a finding here: the aliases `id`, `fileId`, `fileID` and `filePath` of `path` in the inputs. The card ^djmzv41 owns them.
    - next: implement the two findings, then review again.
  timestamp: 2026-12-06T21:06:25.017770+00:00
- actor: claude-code
  id: 01m96jwczqkg26xhdtxc69dm3w
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — removeFile, addFolder and removeFolder
    - test: green — swift test, 3498 tests passed
    - commit: e32557b4
    - review: findings — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphMutations.swift:120, Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphMutations.swift:373 (lines of a2de68ed)
  timestamp: 2026-12-06T21:06:43.319216+00:00
- actor: claude-code
  id: 01m96k8k6vbjzexkccep9xpyaq
  text: |-
    ### implement — changed
    - evidence: commit 48a204940a2e3d2a869390e420225cbc42953ddd on top of cc699ad5, on the branch worktree-agent-a9992ba94a11c66f1 (local, not pushed). 4 files: FilesGraphMutations.swift, FilesGraphMutationTests.swift, Goldens/files.graphql, docs/GUIDE.md. RED: 4 issues in 134 tests, because the schema had no field `file`. GREEN, filtered run of the files suites: exit code 0, 567 tests in 54 suites passed, 0 compiler warnings. The full run waits for the coordinator.
    - `RemoveFilePayload.file` is always null, as `RemoveMarketplacePayload.marketplace` is. The helper is `removeItem(in:path:correction:verb:)`.
    - next: review.
  timestamp: 2026-12-06T21:13:22.907893+00:00
- actor: claude-code
  id: 01m96kk7407wprpcka61fd166q
  text: |-
    ### review — clean
    - evidence: `review sha cc699ad5..48a20494`: 0 findings, 0 confirmed, 0 refuted, 0 failed of 7 tasks. The five Swift rule scripts, by hand on the 2 changed Swift files at 48a20494, gave no finding. The reviewer ran no test.
    - finding 1 is corrected: `RemoveFilePayload` has `id`, `path` and the nullable item `file: File`, which is always null. The Swift type, the schema type, the golden, the guide and the test agree with the contract. The contract gives no `layer` for a file.
    - finding 2 is corrected: `removeFile` and `removeFolder` are thin callers of the one helper `removeItem(in:path:correction:verb:)`. The order of the steps did not change: the refusals, the location, the verb, the correction, the path. No other remove in the file repeats these steps.
    - next: the full test run and the merge. The branch worktree-agent-a9992ba94a11c66f1 is not merged into main.
  timestamp: 2026-12-06T21:19:10.976795+00:00
- actor: claude-code
  id: 01m96kkpqhsp6dyqrnrmrbdveh
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — 4 files
    - test: green — the files suites, 567 tests in 54 suites passed; the full run follows on the merged code
    - commit: 48a20494
    - review: clean — 0 findings, 2 earlier findings checked
  timestamp: 2026-12-06T21:19:26.961360+00:00
depends_on:
- 01M95X0T4PJ19AH8HM3JGM4QRF
position_column: done
position_ordinal: ffffffffb880
title: '`removeFile`, `addFolder` and `removeFolder` in the `files` endpoint'
---
The `files` endpoint is read-only today. Each mutation uses the one `FileContext` and the `PathGuard` of the verbs, so the endpoint and `tools.files` obey the same limits. A file has no `layer`, no `enabled` and no diagnostics.

- [x] `removeFile(input:)` does the work of `tools.files.delete`.
- [x] `addFolder(input:)` does the work of `makeDirectory`, and `removeFolder(input:)` the work of `removeDirectory`, with `recursive`.
- [x] The aliases `deleteFile`, `makeDirectory` and `removeDirectory`.
- [x] The payload of a remove has `id` and the path.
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

> Scope: `review sha a8450849..e32557b4` — reviewed the diffs only — lines this change added or modified. 5 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `Tests/FoundationModelsMultitoolTests/Goldens/files.graphql` — no validator matches this file
> - `docs/GUIDE.md` — no validator matches this file

> The line numbers are those of a2de68ed. The two findings are still in the code there. The reviewer read the golden and the guide by hand against the contract.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphMutations.swift:120` `catalog-contract/the item` — `RemoveFilePayload` has no item field. The contract says: "The payload of `remove<Noun>` has `id`, `layer`, and the item that applies after the remove, or null." The table of the contract removes `layer` for the noun `file`, but it does not remove the item. This change removed the field `file`, which was there before. The noun `marketplace` also has no layer, and its `RemoveMarketplacePayload` keeps the item `marketplace`, which is always null. Put the nullable field `file: File` back in `RemoveFilePayload`, and keep `id` and `path`. Change the schema type, the golden `files.graphql`, the guide and the tests of `removeFile` to agree.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphMutations.swift:373` `reuse/reuse` — removeFolder repeats the body of removeFile: the same write wrapper, the same removableURL guard, the same require(no:) on the correction, the same clientPath, and the same id and path payload. Only the verb call and the payload fields differ. A parallel copy diverges over time, so the shared steps should be one helper that takes the verb as a parameter. Extract a private helper, for example removeItem(in:path:verb:), that runs the write, resolves the removable URL, calls the verb, checks the correction, and returns the client path. Keep removeFile and removeFolder as thin callers that build their own payloads.

#tool-consistency