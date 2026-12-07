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
depends_on:
- 01M96VDBJGFGNR04G9EF0WXG25
position_column: review
position_ordinal: '9380'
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

- [ ] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:30` (card, What: "when ONE sentence is true for each operation with no loss of meaning") — The shared text of `env` is false for `edit mcp server`. It says "The full list of the env variables that are not secret", so the secret variables stay. But `MCPServerUpdate.applied(to:)` uses `env ?? oldEnv`, and `oldEnv` also has the `keychain:` references of the secret variables. So an edit with `env` replaces the whole env. The old text of the edit said "they replace all", and `UpdateMCPServerInput.env` of the endpoint says "they replace the whole env". Failure: a server has `LOG=info` and the secret `API_TOKEN`. A model sends `edit mcp server` with `env` = `["LOG=debug"]` and no `secretEnv`. The entry loses its reference to `API_TOKEN`, with no approval, because `changesWhatRuns` does not look at `env`. The server then starts with no token. Correction: the text of the edit tells that the list replaces the whole env, also the secret variables, and that each secret variable must be in `secretEnv` again. Use an own text with a reason in the golden, or one sentence that is true for the two operations.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:49` (card, What: "when ONE sentence is true for each operation with no loss of meaning") — The shared text of `id` is false for `unarchive session`. It says "You can give any session that you can see." But `requireChange(of:by:)` refuses the full id of a session that is not archived (`NOT_ARCHIVED`), and the scope `.archived` gives `NOT_FOUND` for its short id and its slug. The old text said "The archived session" and "only an archived session that you can see". The commit moved this rule to the description of the operation, and `SchemaFusion.fuse` does not put the description of an operation in the fused schema: it uses only the op string and the parameters. Failure: a model with the direct tool reads the text, takes a session of `list sessions`, sends `unarchive session` with its short id, and gets `NOT_FOUND` for a session that it sees in the list. It has the same cause as the finding SessionsToolText.swift:43 of iteration 1 of ^f0wxg25: one text for operations with different rules. Correction: `unarchive session` keeps its own text, and the reason of `id` in the golden names it.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolForkOperation.swift:34`, `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText+Parameters.swift:19` and `:24` (card, What: "with no loss of meaning") — Three facts are not in the fused schema now, because the descriptions of the operations are not in it. (1) The text of `id` of `fork session` said "The default is your session, forked at this call. Another session is forked at its last completed turn." Now only the description of the operation has it, and the description of the tool says only "the fork has the history up to this call". (2) The text of `thoughts` of `read session` said that the numbers of the messages are the same. Now only the description of the operation has it. (3) The text of `offset` of `read session` said that the default is 1. Now no text of the tool has it, also not the verb in code mode. Failure for (1): a model with the direct tool forks another session by its id during a turn of that session, and expects the history up to the call. `ForkSession.execute` uses `.lastCompletedTurn`, so the fork does not have the running turn. Correction: give these facts in the texts of the parameters, or in the description of the tool.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsTool.swift:79` — The doc comment of `operations` is an old rule that is false now. It says that the schema has the text of the first operation for a shared parameter, and "Thus the guide of that first operation must be true for each operation that has the parameter." With Extras 8571cd8 the schema has each text with the names of its operations, and the header of `SessionsToolText+Parameters.swift` tells the new rule. Failure: a developer adds an operation, obeys this comment, and writes the cases of each operation into the text of the first one, with their names. The schema then names the operations two times, and the text of the first verb in code mode again tells about other operations. Correction: write the new rule, or refer to the file of the parameter texts.
- [ ] `Sources/FoundationModelsMultitool/Resources/skills/sessions/SKILL.md:181` — The `sessions` skill still has the old text of `limit` of `search sessions`: "the most sessions to give, 1 or more". It has the same cause as the finding SessionsToolSearchOperation.swift:90 of ^f0wxg25 (iteration 3), which this commit corrected in the tool only. The limit does not count the sessions of other agents. Failure: a model that uses the skill sends `limit` 1 and gets 1 session of this server and at most 20 sessions of other agents. Correction: give the skill the rule of the tool text.
- [ ] `Tests/FoundationModelsMultitoolTests/SharedParameterTextTests.swift:53` (card, Tests: "for each operation tool" and "A new difference fails the test") — `makeCases()` has a list of two tools that a person wrote, and no check finds a third one. The doc comment says "Makes each operation tool of the package." Failure: a developer adds a third operation tool with different texts for one parameter. `eachToolTypeIsInTheCheck` makes the developer add it to `tools()` of `ToolParameterDescriptionTests`, but not to `makeCases()`. The two tests of this file pass, and the new tool is not in the golden. Correction: take each `OperationDescribing` tool from the one list of `ToolParameterDescriptionTests`, or compare the types of `makeCases()` with the operation tools of that list.