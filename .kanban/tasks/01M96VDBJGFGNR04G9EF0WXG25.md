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
- actor: wballard
  id: 01m971j631p4jgtcssvj855ykx
  text: |-
    ### implement — changed
    - evidence: ea6dc0ca on the branch tag-rule, head 77152f41 (from origin/main 73c22ce3). swift test: 3727 tests in 312 suites passed, with Extras e19286f and Router e678ef3d.
    - The check of the tool types does not read the sources now. `ToolConformances` (tests only) reads the conformance records that the compiler writes in the test process. It finds each type of the module that conforms to `Tool`: through a refined protocol, through an extension, and also a generic or private type. A test proves it with `NotesOperationTool` and with a generic type that an extension makes a tool.
    - The correction of the macro changed 26 descriptions of the sessions tool. Before it, the model got the doc comment, so none was empty. No alias and no allowed value changed.
    - next: review
  timestamp: 2026-12-07T01:23:17.217890+00:00
- actor: claude-code
  id: 01m971njemg7gbm1390857196z
  text: |-
    ### review — findings (3484c54c and 58cc51f2, the engine part and the part by hand)
    - evidence: `review sha 605de58b..73c22ce3`, run one time: 35 tasks attempted, 0 failed, 0 skipped. 3 findings confirmed and 7 refuted in the full range. 1 of the 3 confirmed findings is on this card, on a line of 58cc51f2. The engine part of 3484c54c is complete, 0 findings. The engine part of 58cc51f2 is complete, 1 finding. The part by hand has 3 findings, all on 58cc51f2.
    - The lines are those of 73c22ce3.

    The finding of the engine, word for word (it is in the code):

    - [ ] `Tests/FoundationModelsMultitoolTests/SessionsSharedParameterTests.swift:135` `swift/optionals` — The test uses `guard let id = ... else { continue }`. A test must not use `guard`. The `continue` skips the operation with no assertion, so a broken schema or descriptor list can make an operation pass without being checked. Select the operations that have an `id` parameter before the loop, for example `let withID = tool.operationDescriptors.filter { op in op.parameters.contains { $0.name == "id" } }`. In the loop, bind the parameter with `let id = try (hash)require(operation.parameters.first(where: { $0.name == "id" }))`. Then the test cannot skip an operation silently.

    In this finding, "(hash)" is in the place of the hash sign, because a hash word in a card becomes a tag.

    The findings of the part by hand:

    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolOperations.swift:129` — The text of `id` is not true for one case of `edit session`. It says "With no id, each other operation acts on your session." But `answerChange` refuses an `edit session` that has `archived` and no id (`noArchiveTarget`). The text of `archived` tells it, but the text of `id` says the opposite. Correction: the text of `id` also names `edit session` with `archived`.
    - [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolOperations.swift:68` — The text of `limit` is not true for `search sessions`. It says "The most sessions to give". But the limit applies only to the sessions of this server. A search with no session filter also gives the sessions of other agents, at most 20 (`ExternalSessionSearchResult.maximumCount`), and `searchAnswer` shows all of them. Failure: a search with limit 1 can show 21 sessions. Correction: the text tells that the limit of `search sessions` does not count the sessions of other agents.
    - [ ] `Tests/FoundationModelsMultitoolTests/SessionsSharedParameterTests.swift:125` — The test of the groups of `id` removes each id from the answers before it compares them, and it accepts each pair of equal answers as "acts on the session of the caller". Two failures stay hidden. (1) An operation that with no id acts on a different session passes when its answer has only the id: the answers of pin, unpin, tag, rename, update share and stop sharing have no other name of the session. (2) An operation with an optional `id` that gives the same error with and without the id passes, for example when it needs a parameter that is not in `fields`, or when it needs the external session host, which the test does not give. This occurs now: `update share` and `stop sharing` give only "has no share" in the two calls, because the sharer of the test has no share. Correction: keep the difference between the id of the caller and each other id, give the sharer a share, and refuse an answer that is an error.

    The answers to the questions of this review:

    - The ten shared texts, compared with the code of each operation: `agent`, `archived`, `folder`, `message`, `source`, `tags`, `thoughts` and `title` are true for each operation. `id` and `limit` have the two findings above.
    - The test of the groups can fail for a new operation in a wrong group or in no group in the usual cases: a required `id` that the text does not name, an optional `id` that the text puts in "need the id", and an operation that gives the list and is not named. It cannot fail in the two cases of the finding above. The golden test also fails for each new operation with `id`, because the line of the operations changes.
    - The earlier finding `ToolParameterDescriptionTests.swift:101`: still open on main. The expression still accepts only `Tool` and `GraphQLEndpointTool`, reads each line alone, and does not read the extensions.
    - The earlier finding `SessionsToolText.swift:43`: corrected on main by 58cc51f2. `shownSessionReference` is gone, and the text of `id` names `show session` for the list.

    - refuted by the engine, on a line of this card: `SessionsSharedParameterTests.swift:38` `reuse/reuse`.
    - not checked: no validator matches `sessions-shared-parameters.txt`; the part by hand read it. No test ran by hand. The defaults that a host resolves (the agent and the folder of a new session, the folder of a continued session, the accepted sources) were compared with the contract in Extras e19286f, not with the host in ACPAgent.
    - next: correct the 4 findings and the open earlier finding.
  timestamp: 2026-12-07T01:25:08.180572+00:00
- actor: claude-code
  id: 01m971vwxgfnrqscvw74j4y7fx
  text: |-
    ### review — findings (ea6dc0ca, the part by hand)
    - evidence: 2 findings in the section of 2026-12-06 19:30: ToolConformances.swift:23 with ToolParameterDescriptionTests.swift:101, and ToolConformances.swift:55, :58, :90, :99 (the script of the magic numbers). The four other scripts gave no result on the two changed files.
    - earlier findings of iteration 1: the forms that the first one names (a refined protocol, an extension, a declaration on more than one line) are corrected, and `theSearchFindsEachForm` fails without the correction for the first two. The second one is corrected on main by 58cc51f2. The two boxes stay checked. The first new finding has the same cause as the first finding of iteration 1.
    - verified: the check cannot pass with no type found, because it expects `SessionsTool`. The search reads each loaded image, so the order of the load has no effect. The layout of the records is the Swift ABI of the Apple platforms, and not data of one runtime version. A small program outside this repository found a private generic type with an extension in a debug build and in an optimized build with testing on. CI uses a debug build. `Sources` has only the one module FoundationModelsMultitool, so each tool type of the package is in the search.
    - safe to push: yes. The check is better than the check on main.
    - not checked: the engine part is open. No build and no test ran in a checkout of this repository. The 4 findings on 58cc51f2 in the comment before this one are not in the scope of this review.
    - next: correct the 2 findings, then run the engine review.
  timestamp: 2026-12-07T01:28:35.504812+00:00
- actor: claude-code
  id: 01m971x8myfrcb65021pkqsjzs
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 3484c54c and 58cc51f2 (on main), ea6dc0ca (tag-rule)
    - test: green — swift test on 77152f41, 3727 tests in 312 suites passed
    - commit: ea6dc0ca (tag-rule), not pushed
    - review: findings — by hand on ea6dc0ca: ToolConformances.swift:23 with ToolParameterDescriptionTests.swift:101, ToolConformances.swift:55, 58, 90 and 99; engine and by hand on 58cc51f2: SessionsSharedParameterTests.swift:135, SessionsToolOperations.swift:129, SessionsToolOperations.swift:68, SessionsSharedParameterTests.swift:125; the engine part of ea6dc0ca is open
    - the cause "the check does not find each tool type" is there for the second time
  timestamp: 2026-12-07T01:29:20.286879+00:00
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

- [x] `Tests/FoundationModelsMultitoolTests/ToolParameterDescriptionTests.swift:101` (card, Tests: "It must find new tools with no change of the test") — The check of the new tool types does not find each tool type. The regular expression accepts only `Tool` and `GraphQLEndpointTool` in the conformance list. In Extras 9c32a85, `OperationDescribing`, `ForkableTool`, `SubmissionBoundaryTool` and `AgentLaunching` also refine `Tool`. The test also reads each line alone, so it does not find a declaration on more than one line, and it does not look at `extension X: Tool`. Failure: a developer adds `public struct NewTool: OperationDescribing {` (the form that `NotesOperationTool` in the fixtures has) with an empty description, and does not add it to `tools()`. The expression does not match that line (verified with the same expression), `declared` does not contain `NewTool`, and the two tests pass. Correction: find the types that conform to each protocol that refines `Tool`, read the full text of the file and not each line, and include the extensions.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:43` (card, What 2: "is the new text correct for the model?") — The new text of `id` in the fused schema of the `sessions` tool is not correct for most operations. `SchemaFusion` uses the description of the first operation that has the name, and that is `ShowSession`. So the one `id` of the fused schema now says "Optional. The session: ... With no id, you get the list of the sessions." The old text started with "The session to show", so it told that it is for `show session`. The new text does not name the operation. Failure: a model that uses `SessionsTool` directly reads this text and sends `{"op": "pin session"}` or `{"op": "fork session"}` with no id to get a list. The tool pins or forks the session of the caller. `archive session` refuses the call. Correction: the text must be true also in the fused schema, for example "With no id, show session gives the list of the sessions."

## Review Findings (2026-12-06 19:30)

Part by hand, range ea6dc0ca~1..ea6dc0ca. The lines are those of 77152f41. The engine part is open. Each path is below `Tests/FoundationModelsMultitoolTests/`.

- [ ] `Fixtures/ToolConformances.swift:23` and `ToolParameterDescriptionTests.swift:101` (card, Tests: "It must find new tools with no change of the test") — The comparison uses only the simple name of a type, with no outer type, so a tool with the same simple name as a tool in the list is hidden. It has the same cause as the first finding of iteration 1: the check does not find each tool type. Failure: the module has `List`, `Search`, `Read` and `Status` as tools. A developer adds `enum Tasks { struct List: Tool { ... } }` with an empty description, and does not add it to `tools()`. `typeNames(in:)` gives one `List` for the two types, `checked` has `List` of the files, and the two tests pass. Verified with the same `ToolConformances.swift` in a small program outside this repository: `List` and `Tasks.List` give one name. Also, the doc comment says that there is one record for each type that conforms, but a subclass of a tool class has no record of its own (verified in the same program), so the search does not find it. Correction: compare the full name with each outer type, or the identity of the type, and write the limit of the subclass in the doc comment.
- [ ] `Fixtures/ToolConformances.swift:55`, `:58` (two times), `:90` and `:99` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. The literals are the position 3 of the flags, the shift 3 and the mask 7 of the kind of the reference, the mask 0x1F of the kind of a context, and the position 2 of the name. Failure: the script of the rule reports these five literals, so the engine part of the review reports them too. Correction: give each one a name in a `static let`, as `fieldSize` has.