---
comments:
- actor: claude-code
  id: 01m95v2mf71zqaqvev1mf2f5s9
  text: |-
    ### implement — stuck
    - evidence: I made no code changes. The catalog contract (TestudoApp features/catalog-contract.md) gives `file` as a catalog noun. Thus the contract gives the mutations `addFile` (alias `createFile`), `updateFile` (alias `editFile`) and `removeFile` (alias `deleteFile`), and the query `file(id:)` with `path` as the key and `id` as an alias. The task and D251 (i) ask for one mutation for each write verb of `tools.files`: write, edit, patch, delete, makeDirectory and removeDirectory. They also ask for queries for glob and grep, with "the parameter names are the names of the verbs (D250)". The contract does not give these field names. It does not tell which of write, edit and patch is `addFile` or `updateFile`. It does not give a name for makeDirectory, removeDirectory, glob or grep (directories are not the `file` noun). Also, `delete` is an alias of `removeFile` in the contract, and it is a verb name in the task.
    - question for the TestudoApp coordinator: What are the exact GraphQL field names (and aliases) for the `files` endpoint? (1) The mutations for write, edit, patch, delete, makeDirectory and removeDirectory. (2) The queries for glob and grep. For example: is it one mutation for each verb (`writeFile`, `editFile`, `patchFiles`, `deleteFile`, `makeDirectory`, `removeDirectory`) and the queries `glob` and `grep`, or the contract shape `addFile`/`updateFile`/`removeFile`, with the verbs as aliases or as input modes?
    - next: The coordinator answers the question and adds the names to the contract. Then implement starts again.
  timestamp: 2026-12-06T14:10:41.767168+00:00
- actor: claude-code
  id: 01m95v3hd6aw2j1qtsmr7n4ddm
  text: |-
    ### finish iteration 1 — stuck
    - implement: stuck — the catalog contract does not give the GraphQL field names for the file verbs (write, edit, patch, delete, makeDirectory, removeDirectory, glob, grep). No files changed.
    - test: not run
    - commit: none
    - review: not run
    - next: the question was sent to the TestudoApp coordinator session (2026-12-06). Continue when it answers.
  timestamp: 2026-12-06T14:11:11.398004+00:00
- actor: claude-code
  id: 01m95v4h0be5q828emz56v9kkp
  text: |-
    Answer of the TestudoApp coordinator (2026-12-06). The rule: where a verb of `tools.files` does the work of a catalog operation of the `file` noun, the field has the contract name and the tool verb is an alias (D251 (a), D86). Where a verb is not a catalog operation, the field has the name of the tool verb (D250 (a)). One table gives the same aliases on the two sides (D250 (b)).

    Mutations:
    - `addFile` = tool `write` (create or replace with the full content). Aliases: `createFile`, `writeFile`, `write`.
    - `updateFile` = tool `edit`. Aliases: `editFile`, `edit`.
    - `removeFile` = tool `delete`. Aliases: `deleteFile`, `delete`.
    - `patchFiles` = tool `patch`. It can change more than one file, so it is not a catalog operation. Alias: `patch`.
    - `makeDirectory` = tool `makeDirectory`. A directory is not the `file` noun, so it has no catalog name.
    - `removeDirectory` = tool `removeDirectory`. The reason is the same.

    Queries:
    - `file(id:)`: the key is `path`, with the alias `id`.
    - `glob` and `grep`: the names of the tool verbs.

    Parameters: each field takes the parameter names of its tool verb, with the same aliases.

    The tool also accepts the catalog verbs as aliases of its verbs: `add file` = `write`, `edit file` = `edit`, `remove file` = `delete`. These come from the same table.
  timestamp: 2026-12-06T14:11:43.755087+00:00
- actor: claude-code
  id: 01m95ve9ec60n5m806q6gfh582
  text: |-
    Research (implement, pass 2):
    - FilesGraph ignores the viewer now. FilesGraphContext holds only the change feed. The test `theSchemaHasNoMutation` and the doc comments say "read-only"; they change in this task.
    - The verbs return in-band corrections and do not throw. The mutations call the verb (`Write`, `Edit`, `Delete`, `Patch`, `MakeDirectory`, `RemoveDirectory`, `Glob`, `Grep`) over the same FileContext, so the PathGuard, the size cap and the change journal are the code of the verb. With no ToolContext, the journal keeps the change for a drain when `recordsChanges` is true.
    - The change feed: after a write, the resolver awaits `changes.rescan()`, so the change is in the log before the response. No wait on FSEvents.
    - External refusal pattern: RulesGraphError.externalClientReadOnly in FoundationModelsRules (code EXTERNAL_CLIENT_READ_ONLY). The MCPServers and Sessions endpoints check `viewer?.trust == .external`.
    - Tool verb aliases: VerbSynonyms (Discovery/VerbSynonyms.swift) is the existing table of the tool. `removefile` is already in the files.delete row, `createfile` in files.write. Add `addfile` to files.write and a files.edit row with `editfile`. This needs no new table.
    - Parameter aliases of the tool: ToolInvoker.argumentSynonyms (`path`: file, filepath, ...; `pattern`: query, regex, ...). The endpoint reads this table for the alias rules of each input, so the aliases are the same by construction.
    - Shapes from conventions: inputs are `<Mutation>Input` (EXTRAS-9 rule 7). addFile and updateFile give `File!` (the item, as add/update of the contract). removeFile gives `RemoveFilePayload { id, file }` (the item after the remove, or null; the shape of RemoveRulePayload, with no layer). patchFiles, makeDirectory, removeDirectory, glob and grep give the fields of the result of their verb, without `correction`.
    - Error codes, only contract codes and the existing codes: EXTERNAL_CLIENT_READ_ONLY; FILE_READ_ONLY for a read-only session; PATH_REFUSED for a path that the guard refuses; INVALID_FILE for each other correction of a verb, and for an edit or a patch that did not apply (ambiguous, nearMiss, consumedTarget).
  timestamp: 2026-12-06T14:17:03.692430+00:00
- actor: claude-code
  id: 01m95wbvn37eaxgy8n3pt7hagq
  text: |-
    ### implement — changed
    - evidence: Sources/.../Files/FilesGraph.swift, FilesGraphSchema.swift, FilesGraphMutations.swift (new), FilesGraphSearch.swift (new), Discovery/VerbSynonyms.swift, Invocation/ToolInvoker.swift; Tests/.../FilesGraphTests.swift, FilesGraphMutationTests.swift (new), FilesGraphSearchTests.swift (new), FilesCatalogVerbSynonymTests.swift (new), Goldens/files.graphql; docs/GUIDE.md. Filtered `swift test --filter "FilesGraph|FilesCatalogVerbSynonymTests|VerbAliasHint|ForgivingCalls|CodeContextSynonym|ShellVerbSynonym|ToolInvoker"`: 136 tests in 11 suites passed. Full `swift test`: 3463 tests in 295 suites passed, 0 issues, 0 warnings.
    - notes: Mutations addFile/updateFile/removeFile/patchFiles/makeDirectory/removeDirectory and queries glob/grep call the tools.files verbs over the same FileContext. Field aliases and Query.file `id` are in FilesGraph.rules. The parameter aliases come from ToolInvoker.argumentSynonyms (now internal) through `inEachInput` and byField, so they are the tool aliases. Tool verb aliases: `addfile` added to the files.write row of VerbSynonyms, a new files.edit row with `editfile`; `removefile` was already in files.delete. A bug found and corrected: URL keeps its resource values, so `FilesGraphResolver.kind(at:)` now clears them before each read (a read after a remove gave the old kind). removeFile on a symlink uses the location of the link, as the delete verb does.
    - choices for the coordinator to confirm (not given in the answer): the result shapes (addFile/updateFile give File!; removeFile gives RemoveFilePayload { id, file }; the other fields give the fields of the result of their verb) and the error codes (FILE_READ_ONLY for a read-only session, INVALID_FILE for a correction of a verb or an edit/patch that did not apply, NOT_FOUND for update/remove of an absent path, PATH_REFUSED as in the queries). These use only contract codes and existing codes.
    - next: review.
  timestamp: 2026-12-06T14:33:12.611491+00:00
- actor: claude-code
  id: 01m95wnscw8fn6cez4p3hhbqx7
  text: |-
    ### review — clean
    - evidence: `review sha a78f80c2~1..a78f80c2`. Counts: 0 findings, 0 confirmed, 1 refuted, 7 attempted, 0 failed. The engine reviewed 10 files. It did not review 4 files: 2 files in .kanban/ (ignore rule), Tests/FoundationModelsMultitoolTests/Goldens/files.graphql and docs/GUIDE.md (no validator matches them). The task had no earlier review findings.
    - next: none. The task is in done.
  timestamp: 2026-12-06T14:38:37.980726+00:00
- actor: claude-code
  id: 01m95wp7y2zjdqa1z9sygyyc66
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — 12 files (FilesGraphMutations.swift, FilesGraphSearch.swift and tests are new)
    - test: green — swift test in the implement step, 3463 tests in 295 suites passed
    - commit: a78f80c2
    - review: clean — 0 findings; task in done
  timestamp: 2026-12-06T14:38:52.866175+00:00
- actor: claude-code
  id: 01m95wy88vbm6fdjt54s485k7j
  text: |-
    ### implement — changed
    - evidence: 3 files changed. Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphMutations.swift (the descriptions of addFile, removeFile, RemoveFilePayload and RemoveFilePayload.file, and their doc comments), Tests/FoundationModelsMultitoolTests/Goldens/files.graphql, docs/GUIDE.md (two new bullets in the files endpoint section). FilesGraphSchema.swift needed no change. There is no behaviour change. `swift test --filter 'FilesGraph'`: 78 tests in 5 suites passed. Full `swift test`: 3463 tests in 295 suites passed, exit 0. The build log has one SwiftPM build-system line: "warning: missing creator for mutated node" for the mlx-swift_Cmlx.bundle product. It does not come from the code of this package or from this change.
    - notes: The schema printer of the GraphQL package writes a description with more than 70 characters as a block string, so the new RemoveFilePayload description in the golden is a block string. removeFile still calls item(at:) after the delete. That call gives nil because nothing is at the path, which agrees with the new text "always null".
    - next: review.
  timestamp: 2026-12-06T14:43:15.355201+00:00
position_column: doing
position_ordinal: '8180'
title: Write mutations and search queries in the `files` endpoint
---
The `files` endpoint is read-only: `files`, `file(path:)`, `diffs`, `diff(path:)`. The verbs of `tools.files` write. The endpoint gets the same work (D251 (i)). Each mutation uses the `FileContext` and the `PathGuard` of the verbs.

- [x] Mutations with one `input` for the work of `write`, `edit`, `patch`, `delete`, `makeDirectory` and `removeDirectory`.
- [x] Queries for the work of `glob` and `grep`.
- [x] Each mutation refuses an external client with `EXTERNAL_CLIENT_READ_ONLY`, and obeys `readOnly` of the session.
- [x] Each write goes to the change journal and to the change feed.
- [x] The parameter names are the names of the verbs (D250).
- [x] Tests, docs and the schema fixture.

## Coordinator follow-up (2026-12-06)

The TestudoApp coordinator confirmed the design and asked for two more changes to the descriptions. No behaviour change.

- [x] The description of the `removeFile` field (and/or of `RemoveFilePayload.file`) says: a file has no layer, so the payload has no `layer`, and `file` is always null after a remove, because no lower layer exists.
- [x] The description of the `addFile` field says: `addFile` creates or replaces the file (the `write` verb), so it never gives FILE_EXISTS.

## Context

This task is one part of one piece of work on eight packages: the model tool and the GraphQL endpoint of each catalog noun get one shape. The full design is in the TestudoApp repository: `features/catalog-contract.md` and `features/decisions.md` (D249, D250, D251). The contract below is a copy. Build exactly these names, so each package agrees with the others. If the contract and this task do not agree, or the contract does not cover a case, stop and ask the TestudoApp coordinator; do not select a name of your own.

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

### The item

Each item has these fields: `id`, `name`, `description`, `body`, `path`, `layer { name root }`, `enabled` and `diagnostics`. A noun adds its own fields.

The payload of `remove<Noun>` has `id`, `layer`, and the item that applies after the remove, or null.

### The diagnostics

One type, from the GraphQL toolkit of Extras: `code` (UPPER_SNAKE), `severity`, `id` (the id of the item, or null), `path` and `message`. The severity is `ERROR` (the item does not load), `WARNING` or `ADVISORY`.

### The error codes

`NOT_FOUND`, `<NOUN>_EXISTS`, `<NOUN>_READ_ONLY`, `INVALID_<NOUN>`, `EXTERNAL_CLIENT_READ_ONLY` and `RESYNC_REQUIRED`. A noun adds a code only for a failure that these codes do not cover.

### The order of the work

One package at a time, in the dependency order:

1. FoundationModelsExtras: the one alias table, the shared diagnostic type and the conformance checks.
2. FoundationModelsMarketplaces: the new package, the engine, the `marketplaces` endpoint and the `marketplaces` tool.
3. FoundationModelsSkills.
4. FoundationModelsAgents.
5. FoundationModelsRules.
6. FoundationModelsMultitool.
7. FoundationModelsACPAgent.
8. TestudoApp.
9. FoundationModelsExtras again: remove the `Marketplace` targets and libgit2.

#tool-consistency