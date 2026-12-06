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
position_column: todo
position_ordinal: '8180'
title: Write mutations and search queries in the `files` endpoint
---
The `files` endpoint is read-only: `files`, `file(path:)`, `diffs`, `diff(path:)`. The verbs of `tools.files` write. The endpoint gets the same work (D251 (i)). Each mutation uses the `FileContext` and the `PathGuard` of the verbs.

- [ ] Mutations with one `input` for the work of `write`, `edit`, `patch`, `delete`, `makeDirectory` and `removeDirectory`.
- [ ] Queries for the work of `glob` and `grep`.
- [ ] Each mutation refuses an external client with `EXTERNAL_CLIENT_READ_ONLY`, and obeys `readOnly` of the session.
- [ ] Each write goes to the change journal and to the change feed.
- [ ] The parameter names are the names of the verbs (D250).
- [ ] Tests, docs and the schema fixture.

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