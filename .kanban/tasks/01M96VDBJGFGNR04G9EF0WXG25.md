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

    - [x] `Tests/FoundationModelsMultitoolTests/SessionsSharedParameterTests.swift:135` `swift/optionals` — The test uses `guard let id = ... else { continue }`. A test must not use `guard`. The `continue` skips the operation with no assertion, so a broken schema or descriptor list can make an operation pass without being checked. Select the operations that have an `id` parameter before the loop, for example `let withID = tool.operationDescriptors.filter { op in op.parameters.contains { $0.name == "id" } }`. In the loop, bind the parameter with `let id = try (hash)require(operation.parameters.first(where: { $0.name == "id" }))`. Then the test cannot skip an operation silently.

    In this finding, "(hash)" is in the place of the hash sign, because a hash word in a card becomes a tag.

    The findings of the part by hand:

    - [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolOperations.swift:129` — The text of `id` is not true for one case of `edit session`. It says "With no id, each other operation acts on your session." But `answerChange` refuses an `edit session` that has `archived` and no id (`noArchiveTarget`). The text of `archived` tells it, but the text of `id` says the opposite. Correction: the text of `id` also names `edit session` with `archived`.
    - [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolOperations.swift:68` — The text of `limit` is not true for `search sessions`. It says "The most sessions to give". But the limit applies only to the sessions of this server. A search with no session filter also gives the sessions of other agents, at most 20 (`ExternalSessionSearchResult.maximumCount`), and `searchAnswer` shows all of them. Failure: a search with limit 1 can show 21 sessions. Correction: the text tells that the limit of `search sessions` does not count the sessions of other agents.
    - [x] `Tests/FoundationModelsMultitoolTests/SessionsSharedParameterTests.swift:125` — The test of the groups of `id` removes each id from the answers before it compares them, and it accepts each pair of equal answers as "acts on the session of the caller". Two failures stay hidden. (1) An operation that with no id acts on a different session passes when its answer has only the id: the answers of pin, unpin, tag, rename, update share and stop sharing have no other name of the session. (2) An operation with an optional `id` that gives the same error with and without the id passes, for example when it needs a parameter that is not in `fields`, or when it needs the external session host, which the test does not give. This occurs now: `update share` and `stop sharing` give only "has no share" in the two calls, because the sharer of the test has no share. Correction: keep the difference between the id of the caller and each other id, give the sharer a share, and refuse an answer that is an error.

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
- actor: wballard
  id: 01m9730akydbjdngrzpw419ztm
  text: |-
    ### implement — changed
    - evidence: 7a90afcc. The branch session-conformance 05b640ce has tag-rule and origin/main 44ba00d4. swift test: 3828 tests in 316 suites passed.
    - The text of id says that edit session with archived needs the id, and a test proves it. The text of limit says that a search does not count the sessions of other agents.
    - The test of the groups of id compares the session that the directory, the exporter, the sharer and the message source were asked to change or read. The fixture has a share, but not for share session, which changes only a session with no share.
    - The tool type check compares the name with each outer type. The numbers of the records have names. The comment tells the limit for a subclass. No class of Sources is a subclass of a tool class.
    - next: review
  timestamp: 2026-12-07T01:48:29.182460+00:00
- actor: claude-code
  id: 01m973ccmedqsf70ce5r3vw9kp
  text: |-
    ### review — findings (7a90afcc, the part by hand)
    - evidence: 3 findings in the section of 2026-12-06 19:55: ToolConformances.swift:141 with :35, ToolConformances.swift:87 (the script of the magic numbers, four times), SessionsToolSearchOperation.swift:90. The four other scripts gave no result on the 5 changed Swift files.
    - earlier finding SessionsSharedParameterTests.swift:135 (engine, only in a comment): corrected. The test selects the operations before the loop, and it uses the require macro.
    - earlier finding SessionsToolOperations.swift:129 (only in a comment): corrected. The text of `id` agrees with the code of each operation, and `editSessionWithArchivedNeedsTheID` fails without the text and without the refusal. The own text of `edit session` already had the rule.
    - earlier finding SessionsToolOperations.swift:68 (only in a comment): corrected in the shared text, and the golden file fails without it. The same cause is still in the own text of `search sessions`, which is the third new finding. Each other number and unit in the text of `limit` agrees with the code.
    - earlier finding SessionsSharedParameterTests.swift:125 (only in a comment): corrected. By a read of the test: an operation that acts on the other session fails, because the test compares the ids that the fakes got. An operation that gives the same error with and without an id asks no fake, so it fails too. `update share` and `stop sharing` have a share now.
    - earlier finding ToolConformances.swift:23 (section 19:30): its example, a type in another type of this module, is corrected. The cause stays for an extension of a type of another module, for two private types and for a type in a generic type. This is the first new finding, and the third time for this cause.
    - earlier finding of the magic numbers (section 19:30): the five literals have names. The commit wrote four new literals.
    - verified, the names: a generic tool, a private type in a type, a type in an extension of this module and a type in a function have the same name in the two functions. `Sources` has no tool today that the first new finding hides.
    - safe to push: yes. The check is better than the check on main, and the texts are correct for more operations.
    - not checked: the engine part. No build and no test ran in a checkout of this repository.
    - next: correct the 3 findings, then run the engine review. The card stays in review.
  timestamp: 2026-12-07T01:55:04.462697+00:00
- actor: claude-code
  id: 01m973er84awrq3ggjrjahp2pk
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — the texts of id and limit, the test of the groups of id, the outer names of the tool types
    - test: green — swift test on 05b640ce, 3828 tests in 316 suites passed
    - commit: 7a90afcc (session-conformance), in the next push
    - review: findings — by hand, ToolConformances.swift:141 with :35, ToolConformances.swift:87, SessionsToolSearchOperation.swift:90; the engine part is open
    - the cause "the check does not find each tool type" is there for the third time. The next correction compares the address of the type descriptor and not a name. If the cause comes back, the card is stuck.
  timestamp: 2026-12-07T01:56:21.892320+00:00
- actor: wballard
  id: 01m974h8hjaedkx3reaacraeed
  text: |-
    ### implement — changed
    - evidence: 90b1ea0a on session-conformance. swift test of the branch at 6be73857: 3831 tests in 317 suites passed.
    - The check compares the address of the type descriptor from the conformance record with the address from the metadata of the type. A name is only in the message of a failure. A test has two types with one name, a tool in a generic type and a tool in an extension of String.
    - The limit: a class or an actor, because a subclass has no record of its own. The check fails when the module has a tool that is a class. It has none now.
    - The numbers have names, and `magic-numbers.sh` gives nothing.
    - The text of `limit` of `search sessions` goes to the card 01M972FSHR7X2YV684JZV7RVD1, which is next.
    - next: review
  timestamp: 2026-12-07T02:15:12.690011+00:00
- actor: claude-code
  id: 01m974swxh1745wpb2gb13npj5
  text: |-
    ### finish iteration 4 — findings, with a decision of the coordinator (2026-12-06)
    - implement: changed — the check compares the type descriptors, and the numbers have names
    - test: green — 3831 tests in 317 suites passed on the branch
    - commit: 90b1ea0a (session-conformance), in the next push
    - review: findings — the cause "the check does not find each tool type" is there for two forms: a type of another module with its conformance in our module, and a subclass of a tool class of another module. Our sources have neither.
    - The card was stuck, and this decision releases it: the check ends here, with no more code. Its documents say which forms it finds, and name the two that it does not find. The failure for a class does not find the second form, because a subclass has no record.
    - The own text of `limit` of `search sessions` is on the card for the shared texts (01M972FSHR7X2YV684JZV7RVD1).
    - The card closes after the change of the documents and a clean review.
  timestamp: 2026-12-07T02:19:55.697141+00:00
- actor: wballard
  id: 01m974t3j0h38cn2hkhg8tgbzt
  text: |-
    ### review — findings (90b1ea0a, the part by hand)
    - evidence: 2 findings in the section of 2026-12-06 20:25: ToolConformances.swift:44, ToolConformances.swift:20 with ToolParameterDescriptionTests.swift:106. The five rule scripts gave no result on the two changed Swift files.
    - the cause "the check does not find each tool type" is still there, for the fourth time. By the rule of the comment of iteration 3, the card is stuck. The two forms are a type of another module with its conformance in this module, and a subclass of a tool class of another module. `Sources` has neither form today.
    - earlier findings of the section 19:55: the first one (two types with one name) and the second one (the numbers in ContextKind) are corrected, and their boxes are checked. The third one (SessionsToolSearchOperation.swift:90) is not corrected here. Its box stays open, and the work is on the card 01M972FSHR7X2YV684JZV7RVD1.
    - verified with the same file in a small program outside this repository, in a debug build and in an optimized build: one record with the same address for a struct, an enum, a generic type, a type in one and in two generic types, two private types with one name, a type in an extension of String, of Array, of a type of this module and of a generic type of another module, a conformance in another file, a conformance with a condition, and a type in a function. The address is the same for two forms of a generic type. A class, a generic class, a class with NSObject and an actor of the module have a record with isClass, so the check fails for them. A subclass in the module also has a class of the module above it, which makes the check fail.
    - the limit of the process: in an arm64e build, which has pointers with a sign, the same program stopped with signal 11. The cause of that stop was not examined. The optimized arm64 build is correct.
    - safe to push: yes. The check finds more types than the check on main.
    - not checked: the engine part. No build and no test ran in a checkout of this repository.
    - next: the coordinator decides how the work on the cause continues.
  timestamp: 2026-12-07T02:20:02.496596+00:00
- actor: wballard
  id: 01m975sd05tmy662gtn8hw06eg
  text: |-
    ### implement — changed
    - evidence: 55687de2 (only documents) and 402911ef (the text of `limit` of `search sessions`, with the card of the shared texts). The branch shared-text-constants 1983632a has origin/main 5237e374, with Extras 8571cd8. swift test: 3837 tests in 319 suites passed.
    - The document tells each form that the check finds, and the two forms that it does not find. The sources have neither today.
    - next: review
  timestamp: 2026-12-07T02:37:07.973842+00:00
- actor: claude-code
  id: 01m9762w0dc3jcfp3jmm4fvbet
  text: |-
    ### review — clean (55687de2, the part by hand; the engine part is open)
    - evidence: 0 findings. The five rule scripts gave no result on the two changed Swift files.
    - verified: the document of `ToolConformances` agrees with the code. `types(in:)` keeps a record by the module of the type, so a type of another module is not found. A subclass has no record, and the document now says that the failure for a class does not find it. `descriptor(of:)` gives an address only for a struct and an enum, as the text says. The sources have neither of the two forms today: each extension that adds a tool protocol is for a type of this module, and no tool is a class.
    - earlier findings: each box is checked and stays checked. The two findings of the section 20:25 are closed by the decision in the comment of iteration 4: no more code, and the documents name the two forms. The finding SessionsToolSearchOperation.swift:90 is corrected by 402911ef, and the new golden has the text. The same old text in the skill is a finding on the card 01M972FSHR7X2YV684JZV7RVD1.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran.
    - next: the engine review. The card stays in review.
  timestamp: 2026-12-07T02:42:18.253260+00:00
- actor: claude-code
  id: 01m9764ee1z5cty01cpn96fem3
  text: |-
    ### finish iteration 5 — clean
    - implement: changed — only the documents of the check of the tool types
    - test: green — swift test on 1983632a, 3837 tests in 319 suites passed
    - commit: 55687de2 (shared-text-constants), not pushed
    - review: clean — by hand, no finding, and 9 of 9 earlier boxes are checked. The engine part is open, so the card stays in review.
  timestamp: 2026-12-07T02:43:09.889312+00:00
- actor: claude-code
  id: 01m978k324x27nc84zhdhtwb21
  text: |-
    ### review — clean (engine part of ea6dc0ca, 7a90afcc and 90b1ea0a)
    - range: `review sha aefae278..6cfe1ca5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 4 findings, 13 confirmed, 7 refuted.
    - findings of this card: none. The 4 findings are on lines of d8f8d119, 7a22f438 and d9f606a9.
    - not read by the engine, because no validator matches: the golden `sessions-shared-parameters.txt`, which 7a90afcc changes
    - This pass is only the engine part of these three commits. It did not move the card and did not change its description.

    step: review
    outcome: clean
    evidence: 0 findings on this card; 42 tasks attempted, 0 failed, 0 skipped
    task: ^f0wxg25
  timestamp: 2026-12-07T03:26:06.916499+00:00
- actor: claude-code
  id: 01m989nemjd8bnrk2yn4jw71cn
  text: |-
    ### review — clean (engine part of 55687de2), card moved to done
    - range: `review sha 6cfe1ca5..498be0c5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 3 findings confirmed, 4 refuted. None is on this card.
    - 55687de2: the engine read `ToolConformances.swift` and `ToolParameterDescriptionTests.swift`, 0 findings.
    - engine part of each commit of the card on main: 3484c54c (0 findings) and 58cc51f2 (1 finding, checked) in `605de58b..73c22ce3`; ea6dc0ca, 7a90afcc and 90b1ea0a (0 findings) in `aefae278..6cfe1ca5`; 55687de2 (0 findings) in this run.
    - open boxes: 0.
    - branches outside main: only 2a5e1afd on extras-macro, of 2026-12-06 18:01. It is older than 55687de2 (20:33), so no branch has a newer commit.
    - The card moved from review to done.

    step: review
    outcome: clean
    evidence: 0 findings on this card; 42 tasks attempted, 0 failed, 0 skipped
    task: ^f0wxg25
  timestamp: 2026-12-07T13:04:07.314395+00:00
position_column: done
position_ordinal: ffffffffc080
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

- [x] `Fixtures/ToolConformances.swift:23` and `ToolParameterDescriptionTests.swift:101` (card, Tests: "It must find new tools with no change of the test") — The comparison uses only the simple name of a type, with no outer type, so a tool with the same simple name as a tool in the list is hidden. It has the same cause as the first finding of iteration 1: the check does not find each tool type. Failure: the module has `List`, `Search`, `Read` and `Status` as tools. A developer adds `enum Tasks { struct List: Tool { ... } }` with an empty description, and does not add it to `tools()`. `typeNames(in:)` gives one `List` for the two types, `checked` has `List` of the files, and the two tests pass. Verified with the same `ToolConformances.swift` in a small program outside this repository: `List` and `Tasks.List` give one name. Also, the doc comment says that there is one record for each type that conforms, but a subclass of a tool class has no record of its own (verified in the same program), so the search does not find it. Correction: compare the full name with each outer type, or the identity of the type, and write the limit of the subclass in the doc comment.
- [x] `Fixtures/ToolConformances.swift:55`, `:58` (two times), `:90` and `:99` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. The literals are the position 3 of the flags, the shift 3 and the mask 7 of the kind of the reference, the mask 0x1F of the kind of a context, and the position 2 of the name. Failure: the script of the rule reports these five literals, so the engine part of the review reports them too. Correction: give each one a name in a `static let`, as `fieldSize` has.

## Review Findings (2026-12-06 19:55)

Part by hand, range 7a90afcc~1..7a90afcc. The lines are those of 05b640ce. The engine part is open.

- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/ToolConformances.swift:141` and `:35` (card, Tests: "It must find new tools with no change of the test") — The name of a type is still not its identity, so the check does not find each tool type. It has the same cause as the first finding of iteration 1 and the first finding of iteration 2, so the cause is there for the third time. `name(ofContext:)` does not use an extension context or a private context, and `typeName(of:)` stops at the first generic argument. Verified with the same file in a small program outside this repository. (1) `List` and a `List` that is declared in `extension String` give the one name `List`. The module has the tool `List` of the files. Failure: a developer adds `extension String { struct List: Tool { ... } }`, or the same in a type of Extras, with an empty description, and does not add it to `tools()`. `declared` has only `List`, `checked` has `List`, and the two tests pass. (2) Two private types `Priv` in two files give the one name `Priv`, so the second one is hidden when the first one is in the list. (3) A tool in a generic type, `Box<T>.Inner`, has the name `Box.Inner` in the records and `Box` from `typeName(of:)`. A tool in an extension of a type of another module has `Only` and `String.Only`. Failure: the developer adds such a tool to `tools()`, and `eachToolTypeIsInTheCheck` still fails. The doc comments of the two functions say that the names have each outer type, which is not correct for these types. Correction: compare the identity and not the name: the address of the context descriptor in the record with the address of the descriptor of `type(of: tool)`. Use the name only in the message. Add tests with two types that have one name, with a tool in a generic type, and with a tool in an extension of a type of another module.
- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/ToolConformances.swift:87` (four times) `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants. The literals are 3, 16, 17 and 18 in `ContextKind.named`. This commit wrote them. It has the same cause as the second finding of iteration 2. Failure: the script of the rule reports the four literals, so the engine part of the review reports them too. Correction: give each kind its own name, for example as the cases of an enum with raw values, and make the set from the names.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolSearchOperation.swift:90` (card, What 2: "is the new text correct for the model?") — The own text of `limit` of `search sessions` is still "Optional. The most sessions to give: 1 or more. The default is 20." The commit corrected only the text of the first operation, which the schema of the full tool has. `OperationVerbTool.schema(for:named:)` gives the own text of the operation to the verb in code mode. It has the same cause as the finding `SessionsToolOperations.swift:68` of iteration 2, which is in the comment of the review of 58cc51f2. `search` gives the limit only to the searcher, and `searchAnswer` shows each external session of the page. Failure: a model in code mode calls the verb of `search sessions` with limit 1. It gets 1 session of this server and at most 20 sessions of other agents, but the text says at most 1 session. No test reads this text for this rule. Correction: the text of `SearchSessions.limit` also says that the limit does not count the sessions of other agents, and a test compares it. This is the text of the behavior of today. The new rule for the limit is on the card 01M96RTSA310CA972S1P0JA6SB, and it changes the two texts later.

## Review Findings (2026-12-06 20:25)

Part by hand, range 90b1ea0a~1..90b1ea0a. The lines are those of 6be73857. The engine part is open.

The cause "the check does not find each tool type" is still there. It is there for the fourth time: the first finding of iteration 1, of iteration 2 and of iteration 3 have the same cause. Two forms stay. `Sources` has neither form today.

- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/ToolConformances.swift:44` (card, Tests: "It must find new tools with no change of the test") — The check does not find a type of another module that gets its conformance in this module. `types(in:)` keeps a record only when the module of the type is the module of the check. It does not read the module that declares the conformance. Verified with the same file in a small program outside this repository, in a debug build and in an optimized build: `extension Foreign: @retroactive Tool` in the module `Prog`, with `Foreign` of the module `Other`, is in `types(in: "Other")` and not in `types(in: "Prog")`. Failure: a developer makes a struct of Extras a tool with an extension in `Sources`, with an empty description, and does not add it to `tools()`. `declared` does not have it, and the two tests pass. Correction: also use the module of the conformance. A record of such a conformance has the bit 0x40 in its flags, and the field after the flags is a relative pointer to the context of the module that declares it. The same program read that field, and it gave `Prog` for `Foreign` in the two builds. Use that module when the bit is set, and the module of the type when it is not set. Add a test with a type of another module.
- [x] `Tests/FoundationModelsMultitoolTests/Fixtures/ToolConformances.swift:20` and `Tests/FoundationModelsMultitoolTests/ToolParameterDescriptionTests.swift:106` (card, Tests: "It must find new tools with no change of the test") — The check does not find a subclass of a tool class of another module, and the doc comment says that it finds each class. The comment says that `ConformingType/isClass` finds a class in a module. A subclass inherits the conformance, so this module has no record for it, and there is no class of this module above it that has one. Verified in the same program: `final class ForeignSub: ForeignToolClass` gives no record in its module, and `descriptor(of:)` gives `nil`. Failure: a dependency gets a tool that is an open class, and a developer adds a subclass of it to `Sources` with an empty description. `declared.filter(\.isClass)` is empty, and the two tests pass. No sibling repository has a tool class on its origin/main today. Correction: also find the classes of the module that have a superclass that is a tool. The section `__swift5_types` has the descriptor of each class of the module, also of a subclass.