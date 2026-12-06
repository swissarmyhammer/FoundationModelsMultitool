---
comments:
- actor: claude-code
  id: 01m95y03jed987bwere615d5y4
  text: |-
    ### finish — stuck (blocked external)
    - Precondition not met: the task needs the alias table type of FoundationModelsExtras. On Extras origin/main (615882f, 2026-12-06), card 01M95SEXCXVJCYNJBMB0ZCC147 "One table of names and aliases for a tool and its GraphQL endpoint (EXTRAS-13)" is in todo.
    - next: start this task when EXTRAS-13 is on Extras origin/main.
  timestamp: 2026-12-06T15:01:44.654545+00:00
- actor: claude-code
  id: 01m9630vcvs150b37adfs7c5ye
  text: |-
    Code and tests are written in the worktree agent-a5a5db474fc7042ec. They are not built and not tested, because the coordinator stopped the builds. Nothing is committed.
    - `SessionNames` and `MCPServerNames` hold the alias tables. The resolver of each tool and the name rules of each endpoint read them. No field name changed.
    - `find` stays different on the two sides. `find sessions` is `search sessions` in the tool. `findSessions` is `sessions` in the endpoint, because `find` is a general query verb of the toolkit and that step comes before the aliases. To make the two the same would break a caller (D86). A test records the two meanings.
    - A parameter alias applies to each operation of its noun. Thus a call with no `op` and only `firstMessage`, only `firstPrompt` or only `first` now fits more than one operation, and the tool asks for the `op`. Before, it ran `start session`, `fork session` or `list external sessions`.
    - `sessions` and `mcpServers` are not catalog nouns. The `sessions` tables join the aliases that the two sides had. `get` and `show` are now aliases of `check session`, because the endpoint takes them. The `mcpServers` verbs are the verbs of the contract.
    - next: build, run the two new suites, then run the full `swift test` one time, then commit.
  timestamp: 2026-12-06T16:29:31.931705+00:00
- actor: claude-code
  id: 01m9635rny33wxf74drek9pky7
  text: |-
    Open question for the TestudoApp coordinator: which rule of the catalog contract applies to `find` of the sessions?
    - In the tool, `find sessions` is an alias of `search sessions` (it searches the transcripts).
    - In the endpoint, `findSessions` is the field `sessions` (it lists the sessions), because `find` is a general query verb of the Extras toolkit. The toolkit reads that verb before the aliases of the endpoint.
    - Rule 1 wants the same aliases on the two sides. Rule 3 wants no broken caller (D86). To make the two the same breaks the callers of one side.
    - Until there is an answer, the two present meanings stay, and a test in `SessionsAliasTests` records them.
  timestamp: 2026-12-06T16:32:12.990328+00:00
- actor: claude-code
  id: 01m963639207pkrg5chw4303s4
  text: |-
    Correction of my earlier comment: a call with no `op` runs the same operation as before. The change of the inference is removed.
    - The parameters of a `NounAliasTable` apply to each operation of the noun. Thus the table has only the aliases that each operation of the noun can take. The aliases of `cwd` and `message` of `start session`, of `message` of `fork session` and of `limit` of `search sessions` stay on the operation, and the table reads them from there for the endpoint. Each alias is written one time.
    - `list sessions` does not take `folder` or `first`, in the tool and in the endpoint, as before.
    - A script compared the rules of the inference before and after the change, for each set of keys that fits an operation of the `sessions` tool: 1444 sets ran one operation before, and each one fits the same operation now. The script is a model of the resolver, not a run of the Swift code.
    - `mcpServers` has no parameter alias before or after, so its inference does not change.
    - Not built, not tested and not committed: the builds are on hold.
  timestamp: 2026-12-06T16:32:23.842529+00:00
- actor: claude-code
  id: 01m963nh8nxsxt67hbn81qnkp4
  text: 'Answer of the TestudoApp coordinator (2026-12-06) to the open question about `find`: keep the two present meanings; contract rule 3 applies. `find sessions` stays `search sessions` in the tool, and `findSessions` stays an alias of `sessions` in the endpoint. Rule 1 is about the parameters and their aliases. The verb aliases of the tool and the root field aliases of the endpoint need not be the same set. The doc comment of `SessionNames.toolVerbAliases` records this decision. The question is closed.'
  timestamp: 2026-12-06T16:40:49.685946+00:00
- actor: claude-code
  id: 01m968cse5kkg75tga06w8gt66
  text: |-
    ### implement — changed
    - evidence: commit f3196de0 on the branch worktree-agent-a5a5db474fc7042ec, one commit on main e9ddc866, 16 files. Full `swift test`, one run: 3491 tests in 297 suites passed, exit 0.
    - The new tests can fail: with a sample of the aliases removed, and with the aliases of `start session`, `fork session` and `search sessions` put on the whole noun, 9 of the 12 tests failed. One group of the recorded issues came from a missing suite trait, which is now there. With the tables restored, the 12 tests in 2 suites passed.
    - The contract file was read again: `sessions` and `mcpServers` are not catalog nouns and keep their own access rules, so there is no more change.
    - next: review
  timestamp: 2026-12-06T18:03:26.021295+00:00
- actor: claude-code
  id: 01m9693eqc34h8201d9en66tnr
  text: |-
    ### review — findings
    - evidence: `review sha f3196de0~1..f3196de0`, 16 files: the engine gave 0 findings. The engine did not find the five new files in the main checkout, so the reviewer ran its five Swift tool rules on the files of the commit: 0 findings. The comparison with the card gave 2 findings: Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:212 and Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:135.
    - No broken caller was found (contract rule 3, D86), compared with e9ddc866. A model of the resolver had each set of 1 to 4 keys from the 62 parameter names of the `sessions` tool: 1213 sets ran one operation before, and each one runs the same operation with the same parameters now. No parameter alias is lost. The verbs of the two tools, and the root fields, the arguments and the input fields of the two endpoints, were compared by reading: each old name has the same target. `mcpServers` has no parameter alias before or after. The model is not a run of the Swift code.
    - The case `message` + `folder` cannot find the fault that it is there for: `start session` is the only fit with the fault and without it.
    - next: implement. Correct the two test findings, then review again.
  timestamp: 2026-12-06T18:15:48.716880+00:00
- actor: claude-code
  id: 01m969416jce59gq77680dsh1j
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 16 files
    - test: green — swift test, 3491 tests in 297 suites passed
    - commit: f3196de0 (branch worktree-agent-a5a5db474fc7042ec)
    - review: findings — Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:212, Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:135
  timestamp: 2026-12-06T18:16:07.634014+00:00
- actor: claude-code
  id: 01m969r12a6fk950xj2ebf50ys
  text: |-
    ### implement — changed
    - evidence: new commit 0c8a8c31 on the branch worktree-agent-a5a5db474fc7042ec, 1 file: Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift. After the rebase on main 06140946, the first commit f3196de0 is 80f55143. Full `swift test`, one run: 3508 tests in 297 suites passed, exit 0. The filter run of the two alias suites: 15 tests passed, exit 0.
    - Finding 1: the case `message` + `folder` is out of `inferenceCases`. It has its own test, and the comment of the test gives its purpose.
    - Finding 2: the aliases of each parameter are text, and the test compares the tool and the endpoint with that text. The parameters that only the endpoint has, and the aliases of each mutation, are text also. `fieldCases` now has `publish`, `refresh`, `showSession` and `getSession`.
    - `MCPServersAliasTests` does not have the same cause: its verbs and nouns are text, and `mcpServers` has no parameter alias.
    - The tests can fail: with `q` (of `query`) and `refresh` (of `update share`) out of the tables, 3 tests failed with 7 issues, and each issue was about one of these two aliases. The tables are restored.
    - next: review
  timestamp: 2026-12-06T18:27:02.858176+00:00
- actor: claude-code
  id: 01m96a6jpfe40635j8rs1t1krb
  text: |-
    ### review — findings
    - evidence: `review sha 0c8a8c31~1..0c8a8c31`, 1 file: 3 findings, all in Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift: lines 352, 218 and 398. The engine gave the finding of line 352. The comparison with `SessionNames.swift` and e9ddc866 gave the other two. The reviewer ran the five Swift tool rules, which did not find the file in the main checkout, on the file in the worktree: 0 findings.
    - The two findings of the first review are corrected. The text aliases of each parameter in `parameterAliases` agree with `SessionNames.swift`, with the `@OperationParam(aliases:)` of the operations, and with each tool alias of e9ddc866. The aliases of the 16 mutations and the verbs are text also. The comparison was by reading.
    - Two endpoint aliases of e9ddc866 have no test: `cwd` of `externalSessionChanges`, and `pagedSessions`. The two aliases are still in the product code. No broken caller was found.
    - `git range-diff e9ddc866..f3196de0 06140946..80f55143` shows that the rebase did not change the first commit.
    - next: implement. Correct the three test findings, then review again.
  timestamp: 2026-12-06T18:34:59.663259+00:00
- actor: claude-code
  id: 01m96a74y0nav32089gj97crhr
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 1 file
    - test: green — swift test, 3508 tests in 297 suites passed
    - commit: 0c8a8c31 (branch worktree-agent-a5a5db474fc7042ec)
    - review: findings — Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:352, :218, :398 (the findings of iteration 1 are corrected)
  timestamp: 2026-12-06T18:35:18.336070+00:00
- actor: claude-code
  id: 01m96afj9jrs4zhnkq7m6vy0eb
  text: |-
    ### implement — changed
    - evidence: new commit 4ce93f9b on the branch worktree-agent-a5a5db474fc7042ec, 3 test files: SessionNamesTests.swift (new), SessionsAliasTests.swift and MCPServersAliasTests.swift. After the rebase on main 99f8984a, the earlier commits are 881481ce and d6481650. Full `swift test`, one run: 3524 tests in 298 suites passed, exit 0. The filter run of the three alias suites: 20 tests passed, exit 0.
    - Finding 1: the two tests of a call with no `op` stay separate and call `expectInference(of:)`. The case is not in `inferenceCases`.
    - Finding 2: `endpointParameterCases` has `folder` of `Subscription.externalSessionChanges` with the alias `cwd`.
    - Finding 3: a new test runs `pagedSessions` and `sessionsPage` and shows that each one reaches `sessionPage`.
    - The cause: `SessionNamesTests` has each full table of `SessionNames.tables` as text, and `MCPServersAliasTests` has the full table of `MCPServerNames` as text (verbs, nouns, parameters, root fields and arguments). An alias or a position that is only in the tables, or only in the text, is a failure. The comparison found no more alias that the tests did not write. The text of the aliases of the mutations moved from `SessionsAliasTests` into these tables.
    - The tests can fail: with the entry `externalSessionChanges` and the alias `pagedSessions` out of the tables, 4 tests failed with 5 issues. The tables are restored.
    - Not part of this task: after the rebase, the build gives a warning in FilesGraphTests.swift of main: the macro `require` on `values.volumeSupportsCaseSensitiveNames` is ambiguous.
    - next: review
  timestamp: 2026-12-06T18:39:54.162584+00:00
- actor: claude-code
  id: 01m96gx2tapcp5b735n2pxpvnm
  text: |-
    ### review — clean
    - evidence: `review sha 4ce93f9b~1..4ce93f9b`, 3 files: 0 findings, 7 attempted, 0 failed. The five Swift tool rules of the engine did not find the files in the main checkout, so the reviewer ran them on the three files in the worktree: 0 findings. The same five scripts give findings on their failure fixtures, so they work. For the rule of the disallowed constructs, the call to `swift package describe` was skipped; the three files are below `Tests`, so the result does not change.
    - The three findings of the second review are corrected: the two tests of a call with no `op` use `expectInference(of:)`, and the case is not in `inferenceCases`; `cwd` of `Subscription.externalSessionChanges` is text; `pagedSessions` and `sessionsPage` run and reach `sessionPage`.
    - The common cause is corrected. `SessionNamesTests` compares the seven tables of `SessionNames.tables` with text, and `MCPServersAliasTests` compares the table of `MCPServerNames` with text. The comparison includes each stored property of `NounAliasTable`. Thus an alias or a position that is only in a table, or only in the text, is a failure. The 16 mutations of the removed test are all in the new text. The reviewer compared the tables by reading, and did not run a test.
    - `git range-diff 06140946..0c8a8c31 99f8984a..d6481650` shows that the rebase did not change the two earlier commits.
    - next: merge the branch worktree-agent-a5a5db474fc7042ec into main. The commits are not on main yet.
  timestamp: 2026-12-06T20:32:08.522147+00:00
- actor: claude-code
  id: 01m96gxj3g7awhkr289ckzctac
  text: |-
    ### finish iteration 3 — clean
    - implement: changed — the test tables compare with text
    - test: green — swift test, 3524 tests in 298 suites passed
    - commit: 4ce93f9b
    - review: clean — 0 findings, 5 earlier findings checked
  timestamp: 2026-12-06T20:32:24.176677+00:00
position_column: done
position_ordinal: ffffffffb780
title: The alias tables of the `sessions` and `mcpServers` tools and endpoints
---
- [x] Do this task after FoundationModelsExtras has the alias table type.
- [x] For `sessions` and for `mcpServers`: write the names and the aliases one time, and the tool and the endpoint read the one table.
- [x] Change no name of a field. Only the aliases become the same on the two sides.
- [x] Tests: each alias resolves in the tool and in the endpoint.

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

## Review Findings (2026-12-06 12:15)

> Scope: `review sha f3196de0~1..f3196de0`, 16 files, only the changed lines. The engine gave 0 findings. The engine runs in the main checkout, so its five Swift tool rules did not read the five new files. The reviewer ran these five rules on the 16 files of the commit: 0 findings. The two items below come from the comparison of the change with the card and the contract.

- [x] `Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:212` `card/tests` — The case `message` + `folder` of `inferenceCases` cannot find the fault that it is there for. The comment of the list says that the keys of each case fit one operation only while the aliases of that operation are not on each operation of the noun. This is not true for this case. With the aliases of `cwd`, `message` and `limit` on the whole noun `session`, `start session` is still the only operation that fits: `fork session` has no folder parameter, `list sessions` has no `message`, and `search sessions` needs `query`. Each of the other 10 cases then fits two operations, so each of them can find the fault. Take this case out of the list. If the check that `start session` takes `folder` with no `op` is necessary, put the case in a separate list or test whose comment gives that purpose.
- [x] `Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:135` `card/tests` — `theTwoSidesAcceptTheSameParameterNames` does not show that each parameter alias resolves. It compares the aliases of the tool with the aliases of the endpoint, and the two sides now read the same table. Thus, when an alias goes out of `SessionNames` (or out of the `@OperationParam` that the table reads), it goes out of the two sides and the test stays green. Other tests write some aliases as text, but no test writes these: `q` (`query`), `includeArchived` (`archived`), `fileName` (`path`), `anyone` and `public` (`anyoneWithLink`), `recipient` (`to`), `body` (`message`), `messageId` and `replyTo` (`inReplyTo`), `includeAutomated` (`automated`), `sourceID` (`id`), `from_turn` (`fromTurn`) and `count` (`turns`). The card asks for a test that each alias resolves in the tool and in the endpoint, and contract rule 3 (D86) says that no caller breaks. Write the expected aliases of each parameter as text in the test, and compare the two sides with that list. Do the same for the verbs in `fieldCases`: its comment says that it has the endpoint name of each verb alias, but `publish` and `refresh` alone are not there.

## Review Findings (2026-12-06 12:32)

> Scope: `review sha 0c8a8c31~1..0c8a8c31` — reviewed the diffs only — lines this change added or modified. 1 file(s) reviewed, 0 not reviewed. The engine gave the first item. Its five Swift tool rules did not find the file in the main checkout, so the reviewer ran these five rules on the file in the worktree: 0 findings. The last two items come from the comparison of the text aliases with `SessionNames.swift` and with e9ddc866.
>
> The first item gives two possible corrections. Use the second one, the shared helper. The first one puts the case back in `inferenceCases`, and the review of 12:15 asked to take it out of that list.

- [x] `Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:352` `reuse/reuse` — The new test aCallWithNoOpTakesTheFolderOfAStart repeats the body of the existing test aCallWithNoOpRunsItsOperation (lines 339-346). It builds the fields, calls Self.answer with the op and without it, and asserts the two answers match. The near-match was not extended. The difference is only the op and the fields, which are data that a parameterized case can carry. A second copy of the logic can diverge from the first. Add the message-and-folder case to inferenceCases, with op StartSession.opString and the texts and folder fields, so aCallWithNoOpRunsItsOperation covers it. If the case must stay separate for its explanatory comment, have the new test call one shared assertion helper that takes the InferenceCase, and do not repeat the two calls and expects.
- [x] `Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:218` `card/tests` — No test writes the alias `cwd` of the argument `folder` of `Subscription.externalSessionChanges`. The alias worked in e9ddc866. Now it comes only from the entry `externalSessionChanges` in the `rootFields` of `SessionNames.externalSession`. `parameterCases` and `endpointParameterCases` do not have this position, and the other tests of the subscription write only `folder`. Thus, when that entry goes out of the table, the alias is lost and each test stays green. Add the position `.argument(coordinate: "Subscription.externalSessionChanges")` with the name `folder` and the alias `cwd` as text.
- [x] `Tests/FoundationModelsMultitoolTests/SessionsAliasTests.swift:398` `card/tests` — No test writes the alias `pagedSessions` of the field `sessionPage`. The alias worked in e9ddc866, and it is in the `rootFields` of `SessionNames.session`. `SessionsGraphPageTests` writes only the other alias, `sessionsPage`. Thus, when `pagedSessions` goes out of the table, each test stays green. The card asks for a test that each alias resolves. Add a test that writes `pagedSessions` as text and shows that it reaches `sessionPage`.

#tool-consistency