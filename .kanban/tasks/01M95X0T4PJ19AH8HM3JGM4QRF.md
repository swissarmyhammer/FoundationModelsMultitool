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
position_column: doing
position_ordinal: '8380'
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

#tool-consistency