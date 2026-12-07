---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96y56ryhjc1md3kzx2r6ak5
  text: |-
    ### review — findings
    - evidence: part by hand of 2a5e1afd, 2 findings: ToolParameterDescriptionTests.swift:101, SessionsToolText.swift:43. The five rule scripts gave no result on the two changed Swift files.
    - verified: the 26 changed descriptions agree with the sources. 15 guides use a constant and 11 guides use a literal of more than one line. Each `aliases:` and each `allowedValues:` is an array of literals. Each guide of `mcpServers` is a literal on one line. The other tools do not use the Operation macro.
    - not checked: the engine part is open. No build and no test ran in this review.
    - next: correct the findings, then run the engine review.
  timestamp: 2026-12-07T00:23:46.206343+00:00
- actor: claude-code
  id: 01m96y6mfca5terer6xyd7dwjz
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 1 test file, with Extras 9c32a85
    - test: green — swift test on extras-macro, 3705 tests in 310 suites passed
    - commit: 2a5e1afd, not pushed
    - review: findings — by hand, ToolParameterDescriptionTests.swift:101 and SessionsToolText.swift:43; the engine part is open
    - next: the text of a shared parameter is true for each operation that uses it. This correction goes to main first, as its own commit.
  timestamp: 2026-12-07T00:24:33.004732+00:00
- actor: wballard
  id: 01m96znyegtnkarkt3rsbhdvsm
  text: |-
    ### implement — changed (the shared texts, finding SessionsToolText.swift:43)
    - evidence: 159ab228 on the branch shared-texts, from origin/main 605de58b. swift test: 3705 tests in 311 suites passed, with Extras e19286f and Router e678ef3d.
    - Ten parameters have more than one operation: agent, archived, folder, id, limit, message, source, tags, thoughts and title. The first text of each one was true only for its first operation. Now each text names the cases.
    - The golden file `sessions-shared-parameters.txt` shows the operations and the text of each shared parameter.
    - A test compares the groups in the text of `id` (gives the list, needs the id, acts on the session of the caller) with the real behavior of each operation.
    - The finding about the check of the new tool types stays open.
    - next: review
  timestamp: 2026-12-07T00:50:23.312214+00:00
- actor: wballard
  id: 01m96zpf11c8vknptvjn9cpgvc
  text: 'Correction of the last comment: the commit is 58cc51f2. Do not use 159ab228.'
  timestamp: 2026-12-07T00:50:40.289952+00:00
position_column: review
position_ordinal: 8b80
title: Each parameter of each tool has its description and its aliases with the corrected Operation macro
---
## Why

The `@Operation` macro of FoundationModelsExtras read only a literal text. A `@Guide` whose description is a constant, a static member, an interpolation or a `+` gave the model the doc comment or an empty description, with no error. `aliases:` and `allowedValues:` of `@OperationParam` with a constant were dropped, so some aliases possibly never worked. Extras found 15 such guides in our Sources. Extras origin/main 9e82d02 corrects the macro, also for `.anyOf(constant)`.

Start after the push of the session state (89e1803f with the corrected watch test).

## What

1. Before the update of Extras, write the JSON of the parameters of each tool to a file. Do it again after the update, and compare the two. This gives the list of the changed descriptions, aliases and allowed values.
2. Read each change:
   - A description that was empty or was the doc comment: is the new text correct for the model?
   - An alias that now works for the first time: it must never win against a name that worked before, and a key with no value must never hide a key with a value. This was a repeated fault in the reviews.
   - An allowed value that now applies for the first time: it must not refuse a value that worked before.
3. A test that expects an old text changes to the new text.
4. Update the goldens, the guide and the skills where a text changed.

## Tests

- One test encodes the parameters of each tool as JSON and finds no empty description. It must find new tools with no change of the test.
- For each alias that now works: a call with the alias, and a call with the alias and the old name together.

## Report

Tell the coordinator which parameters had an empty text until now. #tool-consistency

## Review Findings (2026-12-06 18:25)

Part by hand, range 2a5e1afd~1..2a5e1afd. The engine part is open.

- [ ] `Tests/FoundationModelsMultitoolTests/ToolParameterDescriptionTests.swift:101` (card, Tests: "It must find new tools with no change of the test") — The check of the new tool types does not find each tool type. The regular expression accepts only `Tool` and `GraphQLEndpointTool` in the conformance list. In Extras 9c32a85, `OperationDescribing`, `ForkableTool`, `SubmissionBoundaryTool` and `AgentLaunching` also refine `Tool`. The test also reads each line alone, so it does not find a declaration on more than one line, and it does not look at `extension X: Tool`. Failure: a developer adds `public struct NewTool: OperationDescribing {` (the form that `NotesOperationTool` in the fixtures has) with an empty description, and does not add it to `tools()`. The expression does not match that line (verified with the same expression), `declared` does not contain `NewTool`, and the two tests pass. Correction: find the types that conform to each protocol that refines `Tool`, read the full text of the file and not each line, and include the extensions.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:43` (card, What 2: "is the new text correct for the model?") — The new text of `id` in the fused schema of the `sessions` tool is not correct for most operations. `SchemaFusion` uses the description of the first operation that has the name, and that is `ShowSession`. So the one `id` of the fused schema now says "Optional. The session: ... With no id, you get the list of the sessions." The old text started with "The session to show", so it told that it is for `show session`. The new text does not name the operation. Failure: a model that uses `SessionsTool` directly reads this text and sends `{"op": "pin session"}` or `{"op": "fork session"}` with no id to get a list. The tool pins or forks the session of the caller. `archive session` refuses the call. Correction: the text must be true also in the fused schema, for example "With no id, show session gives the list of the sessions."