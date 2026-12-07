---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m975sdheb0jt1s5mq00qf2j7
  text: |-
    ### implement — changed
    - evidence: 402911ef. The branch shared-text-constants 1983632a has origin/main 5237e374, with Extras 8571cd8. swift test: 3837 tests in 319 suites passed.
    - Parameters with different texts: sessions 11 before and 10 after, mcpServers 7 before and 0 after. The package has no other operation tool.
    - Tokens of the JSON schema with the tokenizer of Qwen3.5-9B, with Extras 8571cd8: sessions 2764 before and 2068 after, mcpServers 605 before and 443 after. With the old schema, which had false texts, the coordinator measured 1878 and 408.
    - The texts are in `SessionsToolText+Parameters.swift`, in `SessionsToolText.swift` (the `id`), and in `MCPServersParameterText`.
    - `SharedParameterTextTests` has one golden for the two tools, `operation-tool-shared-parameters.txt`: each shared parameter, its operations, its text, and one line of reason for a difference. A new difference fails. It replaces the golden `sessions-shared-parameters.txt`. `SessionsSharedParameterTests` has only the behavior of a call with no id.
    - The reasons in `SessionsConformanceTests` name ^5aq3yh1.
    - next: review
  timestamp: 2026-12-07T02:37:08.526370+00:00
- actor: claude-code
  id: 01m9762fd3kvckq91jwe95qt6y
  text: |-
    ### review — findings (402911ef, the part by hand)
    - evidence: 6 findings in the section of 2026-12-06 20:50: MCPServersToolOperations.swift:30, SessionsToolText.swift:49, SessionsToolForkOperation.swift:34 with SessionsToolText+Parameters.swift:19 and :24, SessionsTool.swift:79, SKILL.md:181, SharedParameterTextTests.swift:53. The five rule scripts gave no result on the 19 changed Swift files of the three commits.
    - the shared texts that are true for each operation: `limit` of list and read, `offset`, `entry`, `message`, `title`, `tags`, `thoughts` of read and export, `folder` of the operations that find sessions, the two texts of `source`, the `id` of an external session, the `id` with the default of your session, and each text of mcpServers but `env`. The text of `limit` of `search sessions` agrees with the code of today.
    - the 10 differences of the golden: each reason is true, and each difference is necessary. The reason of `id` must also name `unarchive session`, see the second finding.
    - the surfaces: the fused schema and the verbs of code mode read the same parameter metadata, so they have the same texts. The descriptions of the operations are only in the verbs. The endpoint has its own texts, and they are not false for these parameters. The skill has the old text of one `limit`.
    - the golden test: a new difference, a changed text and a new operation with a shared parameter fail. No test can find a reason that is false: a person must read it. A third operation tool passes, see the last finding. The new golden has each of the 12 parameters of the old golden, and the test still reads the text from the schema.
    - Extras: the test target needs cbc4509 or later to compile, because it uses `parameterTextDifferences`. The golden needs 8571cd8 or later, because the texts are joined there. With e19286f7 the test target does not build. By a read of the code, the library uses no new API of Extras and builds with e19286f7. But the fused schema then has only the text of the first operation, which is now false for other operations, for example the `id` of `show session`. A host that takes this commit must also take Extras 8571cd8.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran. The host in ACPAgent was not read.
    - next: correct the 6 findings, the `env` text first, then run the engine review.
  timestamp: 2026-12-07T02:42:05.347213+00:00
- actor: claude-code
  id: 01m9763tjc3nmkq0vp7nj197n3
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — one text for each shared parameter of `sessions` and `mcpServers`, and a golden with a reason for each difference
    - test: green — swift test on 1983632a with Extras 8571cd8, 3837 tests in 319 suites passed
    - commit: 402911ef (shared-text-constants), not pushed
    - review: findings — by hand, 6 findings: MCPServersToolOperations.swift:30, SessionsToolText.swift:49, SessionsToolForkOperation.swift:34 with SessionsToolText+Parameters.swift:19 and :24, SessionsTool.swift:79, SKILL.md:181, SharedParameterTextTests.swift:53. The engine part is open.
    - decision: the review says push, but the push waits for the `env` text, because a model can lose a reference to a secret. The library also passes `namesOperationsInTexts:` explicitly, so that an Extras older than 8571cd8 does not compile.
  timestamp: 2026-12-07T02:42:49.548384+00:00
- actor: wballard
  id: 01m9772vav1w83jx8zmah10j9j
  text: |-
    ### implement — changed
    - evidence: 53edc8af. The branch shared-text-constants c00eeb7c has origin/main 6cfe1ca5, with Extras de9e760. swift test: 3857 tests in 321 suites passed.
    - An edit of an MCP server tells what it removes: env replaces the whole env with the secret variables, command removes the url and the headers, url removes the command, the arguments and the env, args replaces the arguments. An edit of a session tells that a tag that is not in the list goes away.
    - unarchive session, fork session, the offset of read session and the folder of add session have their rules in the parameter texts again.
    - The test takes the operation tools from the one list of ToolParameterDescriptionTests.
    - The two OperationTool calls give namesOperationsInTexts: true, so an Extras before 8571cd8 does not compile. Package.swift follows the main branch of Extras.
    - Parameters with different texts: sessions 11, mcpServers 4. Tokens of the schema: sessions 2258, mcpServers 621.
    - next: review
  timestamp: 2026-12-07T02:59:46.139400+00:00
- actor: claude-code
  id: 01m977jy90hv92fq4qydx6nh53
  text: |-
    ### review — findings (53edc8af, the part by hand)
    - evidence: 1 finding in the section of 2026-12-06 21:06: SessionsToolText.swift:48, the cut of a fork with the own id. It has the same cause as the third finding of iteration 1, part (1). The five rule scripts gave no result on the 14 changed Swift files of 97addc80 and 53edc8af.
    - earlier findings of the section 20:50: the six are corrected for the cases that they name, and their boxes stay checked.
    - verified, `edit mcp server`: `env` replaces the whole env with the references to secrets, `command` on an http server removes the url and each header, `url` on a stdio server removes the command, the arguments and the env, and `args` replaces the arguments. `secretEnv` in the same call keeps a secret variable: `setting(references:)` runs after the replace. A declined secret saves nothing.
    - verified, `sessions`: `tags` of add and edit, the refused `.` of `add session`, `unarchive session`, `remove session` and `archive session`, the default of `offset`, the numbers with the thoughts, and the `offset` of `read external session`.
    - verified, the golden: no reason is false. The reason of `id` does not name the external sessions, which have their own text. The test takes the tools from `ToolParameterDescriptionTests.tools()`, so a new tool type fails there first, and then in the list of the reasons or of the tools.
    - verified, `namesOperationsInTexts: true` is at the two `OperationTool` calls in Sources, and there is no third call. Only Extras 8571cd8 and later has the argument.
    - safe to push: yes. The text of main has the same gap.
    - not checked: the engine part. No build and no test ran.
    - next: correct the finding, then run the engine review.
  timestamp: 2026-12-07T03:08:33.440722+00:00
- actor: claude-code
  id: 01m977mz64tra2ef11pv2ew80x
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the texts tell what a call removes and what it refuses, and the library needs Extras 8571cd8 or later
    - test: green — swift test on eaccf579 with Extras de9e760, 3862 tests in 322 suites passed
    - commit: 53edc8af, on main with eaccf579
    - review: findings — by hand, 1 finding: SessionsToolText.swift:48, the cut of a fork with the id of the own session. The six earlier findings are corrected. The engine part is open.
    - next: the correction is in the branch first-sentences (card 01M9779CQPD935V3CDAQJHCX8K)
  timestamp: 2026-12-07T03:09:39.908701+00:00
- actor: claude-code
  id: 01m978g02twsmscj1hdtj7rpjr
  text: |-
    ### review — clean (3003d416, the part by hand; the engine part is open)
    - evidence: 0 new findings. The open finding of the section 21:06 is corrected, and its box is checked: the text of `id` of `fork session` says "With an id, also your own, the session is forked at its last completed turn." It agrees with `ForkSession.execute`. The golden of the shared parameters, the description of the operation and the `sessions` skill have the same rule.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran.
    - next: the engine review. The card stays in the column review until then.
  timestamp: 2026-12-07T03:24:25.562835+00:00
- actor: claude-code
  id: 01m978j0kfet7wjw8qfaft4hrr
  text: |-
    ### finish iteration 3 — clean by hand
    - implement: changed — the cut of a fork with the own id
    - test: green — swift test on fd36f182, 3874 tests in 324 suites
    - commit: 3003d416, on main in fd36f182
    - review: clean by hand, 0 open items
    - next: the engine part for 53edc8af and 3003d416, then done.
  timestamp: 2026-12-07T03:25:31.631132+00:00
- actor: claude-code
  id: 01m989nzhcdpzn0v3fgadvhejx
  text: |-
    ### review — clean (engine part of 402911ef, 53edc8af and 3003d416), card moved to done
    - range: `review sha 6cfe1ca5..498be0c5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 3 findings confirmed, 4 refuted. None is on this card.
    - 402911ef, 53edc8af and 3003d416: 0 engine findings. These are all the commits of the card on main (b7357741 is the merge).
    - not read by the engine, because no validator matches: the goldens `operation-tool-shared-parameters.txt`, `sessions-shared-parameters.txt` and `operation-tool-first-sentences.txt`, and the sessions `SKILL.md`.
    - open boxes: 0.
    - branches outside main: no commit for this card. The branch first-sentences-2 has newer commits for the card ^qjhcx8k only. The card ^qjhcx8k has an open box from the review by hand on 3003d416 (`SessionsToolForkOperation.swift:29`); it is not on this card.
    - The card moved from review to done.

    step: review
    outcome: clean
    evidence: 0 findings on this card; 42 tasks attempted, 0 failed, 0 skipped
    task: ^zv7rvd1
  timestamp: 2026-12-07T13:04:24.620360+00:00
depends_on:
- 01M96VDBJGFGNR04G9EF0WXG25
position_column: done
position_ordinal: ffffffffc180
title: A shared parameter of mcpServers and sessions has one text where one sentence is true for each operation
---
## Why

The schema of an operation tool has one property for each parameter name, also when several operations have the parameter. A later commit of FoundationModelsExtras will write each different text with the names of its operations. That is correct, but it costs tokens in each session, because a model gets `sessions` and `mcpServers` directly in each normal and sandboxed session.

Extras origin/main cbc4509 has `tool.parameterTextDifferences` on an `OperationTool`. It reports each parameter whose text is different between the operations of one tool. The coordinator counted at fbfebf7b: `sessions` 10 of 30, and `mcpServers` 7 of 8. The texts of `sessions` were corrected in 73c22ce3, so count again.

## What

- Take Extras cbc4509 or later. Move Extras and Router together if it is necessary, and the metadata registry stays at 6514a953.
- For each entry of `parameterTextDifferences` of `mcpServers` and `sessions`: when ONE sentence is true for each operation with no loss of meaning, use one text from one constant in each operation.
- Keep different texts only where the meaning is really different.
- Look also at the other operation tools of this package. Report their counts. Correct them in the same way when they have differences.

## Tests

- A golden of the entries of `parameterTextDifferences` that stay, for each operation tool, each with a reason of one line. A new difference fails the test.
- The test of the shared parameters of `sessions` (`SessionsSharedParameterTests`) and the new golden must not say the same thing two times. Keep the one that finds more faults, or give each one its own subject.

## At the end

Send the coordinator the counts before and after for each tool, and the commit id on main.

Order: after the open findings of ^f0wxg25 and the branch `session-conformance`, because the texts of `sessions` change there. The branch `mcp-connect` changes MCP code, so look at its state first. #tool-consistency

## Review Findings (2026-12-06 20:50)

Part by hand, range 402911ef~1..402911ef. The lines are those of 1983632a. The engine part is open.

- [x] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:30` (card, What: "when ONE sentence is true for each operation with no loss of meaning") — The shared text of `env` is false for `edit mcp server`. It says "The full list of the env variables that are not secret", so the secret variables stay. But `MCPServerUpdate.applied(to:)` uses `env ?? oldEnv`, and `oldEnv` also has the `keychain:` references of the secret variables. So an edit with `env` replaces the whole env. The old text of the edit said "they replace all", and `UpdateMCPServerInput.env` of the endpoint says "they replace the whole env". Failure: a server has `LOG=info` and the secret `API_TOKEN`. A model sends `edit mcp server` with `env` = `["LOG=debug"]` and no `secretEnv`. The entry loses its reference to `API_TOKEN`, with no approval, because `changesWhatRuns` does not look at `env`. The server then starts with no token. Correction: the text of the edit tells that the list replaces the whole env, also the secret variables, and that each secret variable must be in `secretEnv` again. Use an own text with a reason in the golden, or one sentence that is true for the two operations.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:49` (card, What: "when ONE sentence is true for each operation with no loss of meaning") — The shared text of `id` is false for `unarchive session`. It says "You can give any session that you can see." But `requireChange(of:by:)` refuses the full id of a session that is not archived (`NOT_ARCHIVED`), and the scope `.archived` gives `NOT_FOUND` for its short id and its slug. The old text said "The archived session" and "only an archived session that you can see". The commit moved this rule to the description of the operation, and `SchemaFusion.fuse` does not put the description of an operation in the fused schema: it uses only the op string and the parameters. Failure: a model with the direct tool reads the text, takes a session of `list sessions`, sends `unarchive session` with its short id, and gets `NOT_FOUND` for a session that it sees in the list. It has the same cause as the finding SessionsToolText.swift:43 of iteration 1 of ^f0wxg25: one text for operations with different rules. Correction: `unarchive session` keeps its own text, and the reason of `id` in the golden names it.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:34`, `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText+Parameters.swift:19` and `:24` (card, What: "with no loss of meaning") — Three facts are not in the fused schema now, because the descriptions of the operations are not in it. (1) The text of `id` of `fork session` said "The default is your session, forked at this call. Another session is forked at its last completed turn." Now only the description of the operation has it, and the description of the tool says only "the fork has the history up to this call". (2) The text of `thoughts` of `read session` said that the numbers of the messages are the same. Now only the description of the operation has it. (3) The text of `offset` of `read session` said that the default is 1. Now no text of the tool has it, also not the verb in code mode. Failure for (1): a model with the direct tool forks another session by its id during a turn of that session, and expects the history up to the call. `ForkSession.execute` uses `.lastCompletedTurn`, so the fork does not have the running turn. Correction: give these facts in the texts of the parameters, or in the description of the tool.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsTool.swift:79` — The doc comment of `operations` is an old rule that is false now. It says that the schema has the text of the first operation for a shared parameter, and "Thus the guide of that first operation must be true for each operation that has the parameter." With Extras 8571cd8 the schema has each text with the names of its operations, and the header of `SessionsToolText+Parameters.swift` tells the new rule. Failure: a developer adds an operation, obeys this comment, and writes the cases of each operation into the text of the first one, with their names. The schema then names the operations two times, and the text of the first verb in code mode again tells about other operations. Correction: write the new rule, or refer to the file of the parameter texts.
- [x] `Sources/FoundationModelsMultitool/Resources/skills/sessions/SKILL.md:181` — The `sessions` skill still has the old text of `limit` of `search sessions`: "the most sessions to give, 1 or more". It has the same cause as the finding SessionsToolSearchOperation.swift:90 of ^f0wxg25 (iteration 3), which this commit corrected in the tool only. The limit does not count the sessions of other agents. Failure: a model that uses the skill sends `limit` 1 and gets 1 session of this server and at most 20 sessions of other agents. Correction: give the skill the rule of the tool text.
- [x] `Tests/FoundationModelsMultitoolTests/SharedParameterTextTests.swift:53` (card, Tests: "for each operation tool" and "A new difference fails the test") — `makeCases()` has a list of two tools that a person wrote, and no check finds a third one. The doc comment says "Makes each operation tool of the package." Failure: a developer adds a third operation tool with different texts for one parameter. `eachToolTypeIsInTheCheck` makes the developer add it to `tools()` of `ToolParameterDescriptionTests`, but not to `makeCases()`. The two tests of this file pass, and the new tool is not in the golden. Correction: take each `OperationDescribing` tool from the one list of `ToolParameterDescriptionTests`, or compare the types of `makeCases()` with the operation tools of that list.

## Review Findings (2026-12-06 21:06)

Part by hand, range 53edc8af~1..53edc8af. The lines are those of c00eeb7c. The engine part is open.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:48` (card, What: "with no loss of meaning"; the header of `SessionsToolText+Parameters.swift`: the schema does not have the descriptions of the operations) — The text of `id` of `fork session` does not tell the cut for a call that gives the id of the caller session. It says "The default is your session, forked at this call. Another session is forked at its last completed turn." Evidence: `ForkSession.execute` uses `id == nil ? .callingToolCall : .lastCompletedTurn`, so the cut depends on the `id` argument and not on the session. The description of the operation and the `sessions` skill have the correct rule ("With an id"), but the fused schema does not have them. Failure: a model with the direct tool reads its own id in `list sessions`, which has the mark "(you)", and sends `fork session` with that id. The text tells that its session is forked at this call. The fork does not have the running turn. It has the same cause as the third finding of iteration 1, part (1). That finding asked for this older text, and the older text also has the gap. Correction: "The default is your session, forked at this call. With an id, the session is forked at its last completed turn, also your own session."