---
comments:
- actor: claude-code
  id: 01m964trdc3d0px9j41ztfcecc
  text: 'Correction of the TestudoApp coordinator (2026-12-06). This replaces the second checkbox where the two differ. The external client check (D251 (k)) is for the noun `file` only. Do NOT add it to `sessions` or `mcpServers`: they are not catalog nouns, they keep their own access rules, and an external client can act on the sessions that it owns (MT-10, MT-13). For `session` and `mcpServer`, the work is only the alias tables: check the names and the aliases. The contract file (TestudoApp features/catalog-contract.md) says this now.'
  timestamp: 2026-12-06T17:01:09.420203+00:00
- actor: wballard
  id: 01m964yxfjc5rtfh8w7zjb46gv
  text: 'Coordinator correction: the external client check of this task is for the noun `file` only. Do not add it to `session` or `mcpServer`: D251 (k) is for the catalog endpoints only, and an external client can act on the sessions that it owns (MT-10, MT-13). For `session` and `mcpServer` this task checks only the names and the aliases.'
  timestamp: 2026-12-06T17:03:25.682641+00:00
- actor: claude-code
  id: 01m96n8x294fwxktagdeas8131
  text: |-
    Decisions of the coordinator (2026-12-06):
    1. `tools.files.allFiles` is `list`, the same as `tools.files.all`. `tools.files.listFiles` stays `glob`. `allFiles` is in the one table.
    2. `tools.files.edit` accepts `content` (alias `text`) with the rules of `updateFile`: the file must exist, and `content` together with find and replace pairs is an error. The rules are in the edit verb only, and `updateFile` uses that verb. The existing calls of `edit` do not change.
    3. `session` is now a catalog noun, and the card ^47qbhfz does its conformance. This card has only the light check of its names and aliases, and does not change Capabilities/Sessions.
  timestamp: 2026-12-06T21:48:30.153662+00:00
- actor: claude-code
  id: 01m96n949g80xjzza0jfdfc8tj
  text: |-
    ### implement — stuck
    - evidence: commits e6aa470f (the merge of 48a20494) and d671c709 on the branch worktree-agent-a5a5db474fc7042ec. Full `swift test` on 5d84150f, which is on top of them: 3605 tests in 304 suites passed, exit 0.
    - The gap: the catalog check of `file` gives one problem: "The parameter path of list files has no argument of the same name in Query.files." `tools.files.list` gives the entries of the folder `path`. `Query.files` gives the whole tree and takes no argument. `oneSided:` cannot state this, because the endpoint has `path` in other fields, so the statement is not true for the toolkit. `FilesConformanceTests` expects exactly this one problem. The contract does not cover the case, so the second item stays open until the coordinator decides.
    - All the other parts of the check pass, with the columns `[.content]` and the external client check. The stated names of one side are `offset`, `limit` and `format` of the verb `read`: the part and the line anchors that a model reads.
    - `mcpServer`: `MCPServersNameTests` compares the parameters of each operation with its field. Only the tool has `secretHeaders` and `secretEnv`. Only the endpoint has `headerSecrets`, `envSecrets`, `headers` and `enabled`. `MCPServersAliasTests` checks the aliases.
    - `session`: `SessionNamesTests` and `SessionsAliasTests` check the names and the aliases. There is no change in this card.
    - The guide has the names and the codes of the files and of the MCP server registry, and `GuideNamesTests` compares it with the tables. The guide of the sessions is for ^47qbhfz, because that card changes the names.
    - next: a decision on `path` of `list files`
  timestamp: 2026-12-06T21:48:37.552469+00:00
- actor: claude-code
  id: 01m96ny3eaq1h3ws8dfm7tm1mc
  text: |-
    ### implement — changed
    - evidence: commit 7a97c90e on the branch worktree-agent-a5a5db474fc7042ec. Filtered run of the files suites: 779 tests in 102 suites passed, exit 0. The new tests failed first. The full run follows on the merged code.
    - Decision: `Query.files` has the optional argument `path`, with the aliases of `path` from the one table. With no `path`, it gives the whole tree, as before. The catalog check of `file` now gives no problem, so the second item is complete.
    - The verb `list` and the field find the folder with one function, `List.readDirectory(at:)`.
    - The codes: a path that the guard refuses gives `PATH_REFUSED`. An absent folder and a file give `INVALID_FILE` with the correction of the verb, as `Query.glob` does. The `NOT_FOUND` of the endpoint is only for a change or a remove.
    - The paths stay relative to the session folder. For a folder in another root of the session, which the verb `list` accepts, they are absolute, so each id works in `file(path:)`.
    - A hidden, ignored or excluded folder and a package give what the whole tree has below them. For a tracked file in an ignored folder, that is the file.
    - next: review
  timestamp: 2026-12-06T22:00:04.810908+00:00
- actor: claude-code
  id: 01m96pdh641x8rxc7s7kmw5vk7
  text: |-
    ### implement — changed
    - evidence: eb25b070 (the merge of c363b6cd), f506498d (the corrections of the messages) and 9660ca84 (the merge of main 00e94576) on the branch worktree-agent-a5a5db474fc7042ec. Full `swift test` on 9660ca84: 3633 tests in 305 suites passed, exit 0.
    - The test of the messages has 11 more calls, so it has 28. Four of the new calls failed first. When the call gave an absolute path, the correction of `Query.files(path:)` for an absent folder and the `NOT_FOUND` of `updateFile`, `removeFile` and `removeFolder` had the path of the session folder. They now give the relative path.
    - `content` in `edit` and in `updateFile` had the correct form after the merge, because it uses the `write` verb.
    - The conflicts: `edit` keeps the two forms, and the pairs use `shownPath`. `writeContent` is only for `addFile`, so it has `steps` and no `existingFile`.
    - next: review of f506498d
  timestamp: 2026-12-06T22:08:30.404339+00:00
- actor: claude-code
  id: 01m96qs0nxmn9v2hz0ptsr4j3p
  text: |-
    ### review — findings
    - evidence: 5 findings (lines of f506498d) — Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:116, Tests/FoundationModelsMultitoolTests/FilesGraphMutationTests.swift:705, Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphSchema.swift:195, Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphSchema.swift:198, Tests/FoundationModelsMultitoolTests/FilesConformanceTests.swift:96
    - The ranges: `e6aa470f..d671c709`, `5d84150f..7a97c90e` and `f506498d~1..f506498d`, one run of the engine for each. The engine gave one finding for each range. The other three findings come from the check against the contract, by reading the code. No test was run for them.
    - Not recorded, because 7a97c90e corrects it: the finding of the first range on `FilesConformanceTests.swift` (`test-integrity/no-test-cheating`, the expected problem `listProblem`). The test now expects an empty list.
    - The five Swift tool rules, by hand on the 18 changed Swift files of f506498d: no finding.
    - next: implement the 5 findings. For `offset` and `limit`, the coordinator can decide that the endpoint does not have them.
  timestamp: 2026-12-06T22:32:15.293404+00:00
- actor: claude-code
  id: 01m96qt7wmb1fw620pq1gd6n7x
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — the conformance of files, sessions and mcpServers
    - test: green — the merged code: swift test, 3633 tests in 305 suites passed
    - commit: d671c709, 7a97c90e, f506498d (on main with 76c4ab64)
    - review: findings — FilesGraphTree.swift:116, FilesGraphMutationTests.swift:705, FilesGraphSchema.swift:195, FilesGraphSchema.swift:198, FilesConformanceTests.swift:96 (lines of f506498d)
  timestamp: 2026-12-06T22:32:55.444461+00:00
- actor: claude-code
  id: 01m96rqktwb31xpbdj5zrwzd0s
  text: |-
    ### implement — changed
    - evidence: 12650e32, 14 files; full swift test: 3679 tests in 306 suites passed, exit 0
    - The red run showed the two faults of `files(path:)`: an excluded file of the session folder was in the result, and one file had two ids.
    - The id of the session folder itself is now `.` in `files(path:)` and in `file(path:)`. It was an empty text, which `file(path:)` refuses.
    - The same cause in `grep`: one file in another root gave only its name. It now gives the absolute path, in the verb and in the endpoint.
    - Not changed: `glob` and `grep` of a folder in another root give only the files that are in the session folder. `FileWalker.walkAndFilter` drops the other files by design, for the verbs too.
    - next: review
  timestamp: 2026-12-06T22:48:57.948930+00:00
- actor: claude-code
  id: 01m96tpk6gw9g9k00zm4apz38s
  text: |-
    ### review — findings
    - evidence: 1 finding (line of 12650e32) — Sources/FoundationModelsMultitool/Capabilities/Files/GrepEngine.swift:621. It comes from the check by hand.
    - The engine gave no report. `review sha 12650e32~1..12650e32` was sent one time at 22:49:59Z. The sah server runs one review after the other. The call waited and stopped at the limit of 1800 seconds. The log of the server has no session for this range. The call was not sent again, because the task permits one run.
    - The five findings of the first review are corrected in the code, by reading: one rule for the letter case (`FilesGraphFolderNames`), no default arm in the two code tables, the patterns relative to the session folder, one id for each item, and `offset` and `limit` in `Query.file` with only `format` as a stated name of one side.
    - The id `.`: no code in TestudoApp (a45e8a0f) or FoundationModelsACPAgent (9f384474) on origin/main that was found uses an empty id or path of the files endpoint. TestudoApp reads `files` with no path, and `file(path:)` with the path of a file.
    - The five Swift tool rules, by hand on the 12 changed Swift files: no finding. No build and no test was run.
    - next: implement the finding, then run the engine on the new commit and on 12650e32~1..12650e32.
  timestamp: 2026-12-06T23:23:21.680201+00:00
- actor: claude-code
  id: 01m96tqfkc39z113kjrdn8tjpv
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 14 files, the five findings of iteration 1 are corrected
    - test: green — swift test on 12650e32, 3679 tests in 306 suites passed
    - commit: 12650e32 (on main with d077d012)
    - review: findings — by hand: GrepEngine.swift:621 (the texts of Grep.swift:88, Grep.swift:116, GrepEngine.swift:34, GrepEngine.swift:61). The engine gave no report, because its call ended in the queue. The next review runs the engine on 12650e32 and on the correction.
  timestamp: 2026-12-06T23:23:50.764968+00:00
- actor: claude-code
  id: 01m96v2hf6mgwjjct1bkmfzwec
  text: |-
    ### implement — changed
    - evidence: f209d75d on the branch snapshots-internal-tests, Grep.swift and GrepEngine.swift. Only documentation and the name of one private property change (`Candidate.resultPath`). No text that a model reads changed, so no golden and no guide changed.
    - the filtered run of the files suites: 544 tests in 56 suites, 1 test failed (2 issues): the FSEvents test of FilesGraphChangesTests, which another agent corrects.
    - next: review.
  timestamp: 2026-12-06T23:29:53.126939+00:00
- actor: claude-code
  id: 01m96wmhwds7q7qjc1bnkx6ptw
  text: |-
    ### The engine result of iteration 2 (2026-12-06)
    The server completed the run on 12650e32~1..12650e32. The source is the server log, .sah/mcp.12081.log, 23:43:50 UTC: 7 tasks attempted, 0 failed, 0 skipped, 1 finding confirmed, 1 refuted. The finding: FilesGraphFolderTests.swift:211 has a guard with an early return in a test, so the test can pass with no check. The correction goes on the branch other-root-search. The text finding of iteration 2 is corrected in f209d75d.
  timestamp: 2026-12-06T23:57:11.949731+00:00
- actor: claude-code
  id: 01m96xxmb2tcknz6yy66xsjpyg
  text: |-
    ### review — findings
    - evidence: the check by hand of `f209d75d~1..f209d75d` gave 1 finding: Sources/FoundationModelsMultitool/Capabilities/Files/GrepEngine.swift:606, a new comment that is not true for one file in another root.
    - the four places of the finding of 17:30 are corrected, and they are true for the code: `GrepLine.file`, `GrepResult.files`, `GrepMatch.file` and `GrepMatches.files`. The other changed comments of the two files are true too. The change has no new behavior and no new test.
    - still open from before: the engine finding at FilesGraphFolderTests.swift:211 (a guard with an early return in a test). Its correction is on the branch other-root-search, and it was not reviewed here. It is only in a comment, and not in the checklist of the description.
    - tool rules: the five scripts of `code-hygiene` gave 0 findings on the 2 changed Swift files. I ran no build and no test.
    - open: the engine part on `f209d75d~1..f209d75d`, and on the correction of FilesGraphFolderTests.swift.
    - next: implement the two findings, then review again, with the engine.
  timestamp: 2026-12-07T00:19:37.954304+00:00
- actor: claude-code
  id: 01m96yb04thmvpcvmc64j1kzhg
  text: |-
    ### review — findings (the engine part)
    - evidence: `review sha 89e1803f..605de58b`, which has f209d75d: 0 findings (7 tasks attempted, 0 failed, 0 skipped, 4 refuted). The engine part of f209d75d is complete.
    - still open: the 1 finding of the check by hand, Sources/FoundationModelsMultitool/Capabilities/Files/GrepEngine.swift:606, and the earlier engine finding at FilesGraphFolderTests.swift:211, whose correction is on the branch other-root-search. Thus the card stays in review.
    - next: implement the two findings, then review only the corrections, with the engine.
  timestamp: 2026-12-07T00:26:56.026806+00:00
- actor: claude-code
  id: 01m96zhc7z4b5e0p7bgjjd6z3m
  text: |
    ### implement — changed
    - evidence: branch other-root-search, commit 70bcccf9. The two comments of GrepEngine.swift, and the same comment in GlobEngine.swift and FileWalker.swift (that one is in 2d95191c), say that the path of a file out of the session root is absolute. The two tests of the letter case have a declared condition. One full `swift test`: 3714 tests in 310 suites passed.
    - next: review
  timestamp: 2026-12-07T00:47:53.599589+00:00
- actor: claude-code
  id: 01m96zttxp18wsdyqkbdgyw2hm
  text: |-
    ### review — clean (the part by hand), the engine part is open
    - evidence: 70bcccf9~1..70bcccf9, 0 findings. The two open findings are corrected: the comments of GrepEngine.swift, and the test of FilesGraphFolderTests.swift that passed with no check.
    - the comments: `candidateFiles` and `directoryCandidates` of GrepEngine.swift, and `collectMatches` of GlobEngine.swift, are true for the code of the branch. A path in the session root is relative, and each other path is absolute. The same text of FileWalker.swift is in 2d95191c. A search of the other files of the folder found no more text with this cause.
    - the tests: the early return is gone from FilesGraphFolderTests and FilesOtherRootSearchTests, and the two have `.enabled(if:)`. No other test file of the files capability has an early return of this form. The condition reads the volume of the temporary folder of the test run, where the test folders are, and it throws when the system gives no value.
    - a comment has no test, so there is no test that fails without that correction.
    - tool rules: the five scripts gave 0 findings on the 5 changed Swift files.
    - not checked: no build and no test ran in this review. No volume with case-sensitive names was used, so the skip was not seen in a run.
    - next: the engine on 70bcccf9~1..70bcccf9. The card stays in review until then.
  timestamp: 2026-12-07T00:53:03.542994+00:00
- actor: claude-code
  id: 01m96zw2jy21jzemkyh3p9xz3w
  text: |-
    ### finish ledger — clean by hand, the engine part is open
    - implement: changed — the comments in GrepEngine.swift, and the tests that passed with no check
    - test: filtered run, 851 tests passed; the full run of the branch is open
    - commit: 70bcccf9 (other-root-search), not pushed
    - review: 0 findings by hand; the card stays in review until the engine part is clean
  timestamp: 2026-12-07T00:53:44.158297+00:00
- actor: claude-code
  id: 01m98q96ze9wqtfwkheeg3qq5e
  text: |-
    ### review — 2026-12-07 (move of the session)
    - The fix of FilesGraphFolderTests.swift:211 was in 70bcccf9 (branch other-root-search), not on main. Its test part is on main as af33527d: the guard is `.enabled(if: try !Setup.hasCaseSensitiveNames())`, and the volume check reads the test run folder. The grep part of 70bcccf9 (comments of GrepEngine and GlobEngine about other roots) needs the other-root code; it goes with card 01M96RS7X5DPXZJSSFCP0JMSGX. Full run 4077 green. No box is open.
    - Engine: `review sha b0b3384d..6c541dcc` (has af33527d): 0 findings; the tool rule dead-code-swift failed in its fresh build of main (Extras unknownMessage), which the pin step corrects.
    - next: the engine again after the pin step, then done.
  timestamp: 2026-12-07T17:02:06.318178+00:00
- actor: claude-code
  id: 01m98sxv6xxz7vd4s3r48m97zn
  text: |-
    ### review — clean, done
    - Engine: `review sha b0b3384d..6c541dcc` (has af33527d) on the main checkout at main 8fce391e (pins of cb801b60, clean tree, built first): 0 findings, 7 attempted, 0 failed, each tool rule ran. No finding is open; the code is on main. The grep comments of 70bcccf9 go with card 01M96RS7X5DPXZJSSFCP0JMSGX.
  timestamp: 2026-12-07T17:48:19.549732+00:00
depends_on:
- 01M95X0Z42H40G2Z9ZXDJMZV41
- 01M95X10B89E0APB4TX7CWG7PE
position_column: done
position_ordinal: ffffffffc880
title: Conformance of the files, sessions and mcpServers tools and endpoints
---
- [x] Do this task after FoundationModelsExtras has the conformance checks.
- [x] The conformance checks pass for the nouns `file`, `session` and `mcpServer`: the names, the aliases and the external client check.
- [x] One test for each write verb of `tools.files`: the verb and the mutation give the same result on the disk.
- [x] The schema fixtures are current, and the docs list each verb, field, alias and code.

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

## Review Findings (2026-12-06 16:31)

> Scope: `review sha e6aa470f..d671c709`, `review sha 5d84150f..7a97c90e` and `review sha f506498d~1..f506498d`, the five Swift tool rules by hand on the changed files of f506498d (no finding), and a check against the catalog contract. Each line number is a line of f506498d.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphTree.swift:116` `reuse/reuse` — The new folder lookup in `items(below:under:excluding:)` reimplements the case-insensitive same-folder match that `namedAsListed` already performs. It compares `foldedName(of:)` and calls `isSameFolder` on each shown folder, which is the same logic `namedAsListed` applies at line 157. Two copies of the case rule can drift apart, and a later change to the folding or to the same-folder test would have to be made twice. Reuse the existing name rule. Run `namedAsListed` over the walked folders and match `folder` against its result, or extract the fold-and-same-folder predicate into one helper that both `namedAsListed` and `items(below:under:excluding:)` call.
- [x] `Tests/FoundationModelsMultitoolTests/FilesGraphMutationTests.swift:705` `code-hygiene/data-driven` — The new `code` property is a switch over `self` (RefusedCall). Its arms differ only in the constant they return: "PATH_REFUSED", "NOT_FOUND" or "INVALID_FILE". This is a table written out longhand. The switch also has a `default:` arm, so the compiler does not check that every case is covered, and the exhaustiveness carve-out does not apply. A new RefusedCall case that needs a different code would fall silently into the default arm. Write the mapping as a table of rows, for example a static dictionary `[RefusedCall: String]` with an explicit entry for every case, and read the code with a lookup that fails the test when a case has no row. Or keep the switch and remove the `default:` arm, so the compiler checks every case.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphSchema.swift:195` `contract check` — `files(path:)` gives the host exclude patterns to the tree of another root, and the tree matches them relative to that root. `ExcludePatterns` is relative to the session folder, and `List` and `FileWalker.walkAndFilter` match it there. Example: the session folder is `/p/s`, another root is `/p`, and the host pattern is `/private/`. `files(path: "/p")` gives `/p/s/private/key.txt`, which the host excludes, and it does not give `/p/private/a.txt`, which the pattern does not name. Match the patterns against the path relative to the session folder, as the verb `list` does, and add a test with an anchored pattern and another root that holds the session folder.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/FilesGraphSchema.swift:198` `contract check` — The path of an item is absolute for each base that is not the session folder, also when the item is in the session folder. Example: the session folder is `/p/s` and another root is `/p`. `files(path: "/p")` gives the id `/p/s/a.txt`, but `files`, `file(path:)` and `changes` give the id `a.txt` for the same file. The schema says that the path is relative to the session folder, and absolute only for another folder of the session. Make the path with the rule of `clientPath(of:)`, which the other fields use, and add a test that compares the id of `files(path:)` with the id of `file(path:)` for a root that holds the session folder.
- [x] `Tests/FoundationModelsMultitoolTests/FilesConformanceTests.swift:96` `contract check` — The `oneSided:` statements of `offset` (line 96) and `limit` (line 98) hide names that can be on the two sides. Rule 4 of the contract permits a statement only for a name that only one side can have, and `reason` must tell why the other side does not have the name. The two reasons tell only what the parameter is. `Query.file` can take `offset` and `limit` for the lines of `text`, and the contract asks for the same two arguments in the endpoint for the transcript of a session, "with the same names and aliases as the read of a file". Give `Query.file` the optional arguments `offset` and `limit` with the rules of the verb `read`, with no change of a call that does not give them, and remove the two statements. If the endpoint must not have them, get the decision of the coordinator and write the true reason in the statements.

## Review Findings (2026-12-06 17:30)

> Scope: `12650e32~1..12650e32`, by hand: the source and the tests of the change, the five findings of the first review, the catalog contract, and the five Swift tool rules on the 12 changed Swift files (no finding). The engine gave no report. `review sha 12650e32~1..12650e32` was sent one time, waited behind other reviews, and stopped at the limit of 1800 seconds before its work started. The next review must run the engine on this range too. Each line number is a line of 12650e32.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/GrepEngine.swift:621` `contract check` — `grep` of one file in another root now gives the absolute path, but the documentation of the result of the verb still says that the path is always relative. The places are `GrepLine.file` (`Grep.swift:88`), `GrepResult.files` (`Grep.swift:116`), `GrepMatch.file` (`GrepEngine.swift:34`) and `GrepMatches.files` (`GrepEngine.swift:61`). The change corrected the same text only in the endpoint (`FilesGraphSearch.swift`) and in `Candidate.relativePath`. Thus the verb and the endpoint describe one value in two ways. Write in these four places that the path is relative to the session root, and absolute for one explicit file in another root of the session. Correct also the other comments of the two files that call this value a relative or session-relative path.

## Review Findings (2026-12-06 18:16)

> Scope: `f209d75d~1..f209d75d`, the check by hand only. The engine part for f209d75d is not done yet. The line numbers are those of f209d75d.

> The five scripts of `code-hygiene` (`disallowed-constructs`, `function-length`, `idioms`, `magic-numbers`, `missing-docs`) were run by hand on the 2 changed Swift files: 0 findings.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Files/GrepEngine.swift:606` `check by hand: comment that is not true` — The new text of the parameter `sessionRoot` of `candidateFiles` says "the canonical session root that the paths of the result are relative to". This function also makes the path of one explicit file, and for a file in another root that path is absolute (`?? file.path`, line 622). Example: the session root is `/p/s` and the call is a grep of `/other/a.txt`: the path of the result is `/other/a.txt`, which is not relative to the session root. This is the cause of the finding of 17:30 again, and it disagrees with the new text of `GrepMatch.file` in the same file. Say that a path below this root is relative to it, and that each other path is absolute, or refer to `GrepMatch.file`. The same text at line 635 (`directoryCandidates`) is true at f209d75d, because `FileWalker.walkAndFilter` drops each file that is not in the session root. On the branch other-root-search (b7d35d8c), the two texts are there with no change, and a folder of another root gives its files too, so correct the two places.

## Review Findings (2026-12-06 18:40)

> Scope: one finding of the coordinator about a test of f209d75d and older commits.

- [x] `Tests/FoundationModelsMultitoolTests/FilesGraphFolderTests.swift:211` `test that passes with no check` - `guard try !first.hasCaseSensitiveNames() else { return }` lets the test pass with no check on a volume with case-sensitive names. Use a declared condition, so that the run shows a skipped test. `FilesOtherRootSearchTests.swift:181` had the same form. The two tests now have `.enabled(if:)`.
