---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96y5bbv441esd9npmxavwnk
  text: |-
    ### review — findings
    - evidence: part by hand of 77c16ef1, 5 findings: SessionsToolChangeOperations.swift:145, SessionsToolText.swift:90, SessionsToolEditOperation.swift:147, SessionsToolEditOperation.swift:96, SessionsToolEditOperation.swift:99. The five rule scripts gave no result on the four changed Swift files.
    - verified: `removeTags` of the in-memory directory (Extras 9c32a85) and of Router origin/main does not check the rule. `addTags` of the two checks each tag before it writes.
    - older Router: a Router before 06e82fa0 still checks the rule at a removal. An edit that adds `new` and removes `my tag` then writes `new`, and the removal throws. The session has the two tags, and the title does not change. Before this commit, the same edit changed nothing. This is not a finding, because such a Router breaks the contract of `SessionDirectory.removeTags` in Extras.
    - not checked: the engine part is open. No build and no test ran in this review.
    - next: correct the findings, then run the engine review.
  timestamp: 2026-12-07T00:23:50.907394+00:00
- actor: claude-code
  id: 01m96y6v8ewxfsykb5krwkezc4
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 5 files
    - test: green — swift test on extras-macro, 3705 tests in 310 suites passed
    - commit: 77c16ef1, not pushed
    - review: findings — by hand, SessionsToolChangeOperations.swift:145, SessionsToolText.swift:90, SessionsToolEditOperation.swift:147, :96, :99; the engine part is open
    - decision for :96 and :99: first compare the text of the caller with the stored tags exactly as it is. Only if none is equal, apply the normal reading of a tag.
  timestamp: 2026-12-07T00:24:39.950217+00:00
- actor: wballard
  id: 01m971j7ewx3kcp5sq5vv0s0z9
  text: |-
    ### implement — changed
    - evidence: d8f8d119 and 77152f41 on the branch tag-rule (from origin/main 73c22ce3). swift test: 3727 tests in 312 suites passed.
    - A text of the caller that is equal to a stored tag is that tag, to keep, to remove or to add again. Each other text has the normal read. When two stored tags differ only by the hash sign, the exact text decides. The tests run in the tool and in the endpoint.
    - The limit and the punctuation come from `SessionTagRule`. Our code and our texts have no copy. The golden file of the schema has the new text.
    - The doc comment of the change tells the real order of the checks.
    - next: review
  timestamp: 2026-12-07T01:23:18.620317+00:00
- actor: claude-code
  id: 01m971w2jsygac303h2c1x1tph
  text: |-
    ### review — findings (d8f8d119 and 77152f41, the part by hand)
    - evidence: 1 finding in the section of 2026-12-06 19:30: SessionsToolChangeOperations.swift:160, the text of `tags` of `tag session` has no test. The five scripts gave no result on the changed Swift files of the two commits.
    - earlier findings of iteration 1: the five are corrected in the code, and the five boxes stay checked. By a read of the tests: `theExactTextIsTheStoredTag` fails without the corrections for `untag session` and `edit session`, in the tool and in the endpoint. The golden file of the schema fails without the new list of the punctuation. The text of `tag session` has no test (the new finding). The doc comment needs no test.
    - verified, the decision: the exact text comes first in `tag session`, `untag session`, `edit session` and the three mutations, because they all use `SessionChanges.Tags.difference(from:)`. Each other text has the normal reading.
    - verified, the cases: with two stored tags that differ only by the hash sign, the exact text decides. A different letter case is a different tag. Two Unicode normalizations of one text are equal in Swift, so they are one tag. An edit keeps a stored tag outside the rule and adds a new one. `tag session` with the exact text of a stored tag outside the rule writes nothing, so it makes no new tag outside the rule. `add session` has no stored tag, and the directory checks each tag.
    - verified, the writes: the add is the first write, and the directory of Extras e19286f and of Router e678ef3d checks each tag there before it writes. The removal has no check.
    - verified, the limit: our sources have no copy of the limit or of the punctuation of a tag.
    - no change in these commits: the `tag` filter compares the text exactly, so it finds a stored tag outside the rule. A tag token of a query removes one hash sign. An address with a tag obeys the rule, as the contract of Extras says.
    - safe to push: yes.
    - not checked: the engine part is open. No build and no test ran in this review.
    - next: add the test, then run the engine review.
  timestamp: 2026-12-07T01:28:41.305390+00:00
- actor: claude-code
  id: 01m971xfhz84cfkegq5chyqzv1
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the exact text of a stored tag comes first, and the rule has no copy
    - test: green — swift test on 77152f41, 3727 tests in 312 suites passed
    - commit: d8f8d119, 77152f41 (tag-rule), not pushed
    - review: findings — by hand, SessionsToolChangeOperations.swift:160 (no test reads the text of the tags); the five earlier findings are corrected; the engine part is open
  timestamp: 2026-12-07T01:29:27.359510+00:00
- actor: wballard
  id: 01m9730b8x0w4j142p5b5fqxkw
  text: |-
    ### implement — changed
    - evidence: f9350158. The branch session-conformance 05b640ce has tag-rule and origin/main 44ba00d4. swift test: 3828 tests in 316 suites passed.
    - A test compares the length and the punctuation in the text of the tags of tag session with SessionTagRule.
    - next: review
  timestamp: 2026-12-07T01:48:29.853393+00:00
- actor: claude-code
  id: 01m973ac2953mntbhdbtjwcxee
  text: |-
    ### review — clean (f9350158, the part by hand only; the engine part of the new commit is open)
    - evidence: 0 findings in f9350158~1..f9350158, read on 05b640ce. The five scripts gave no result on ToolParameterDescriptionTests.swift.
    - earlier findings: the finding of the section 19:30 (the text of `tags` of `tag session` has no test) is corrected. Its box stays checked. No comment of this card has a finding that is not in a checked box.
    - verified, the test, by a read: with the old literal, the punctuation after the last "and" is only the period, so the second check fails. With only "The tags to add.", there is no number, so the first check fails. With a different limit or a different character in `SessionTagRule`, a copy of the rule fails.
    - verified, the copies: the sources of the sessions have no copy of the number or of the punctuation of a tag. The text "1 to 64 characters" in MCPServerRegistry.swift is the rule of a server name.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran in this review.
    - next: run the engine review. The card stays in review.
  timestamp: 2026-12-07T01:53:58.345120+00:00
- actor: claude-code
  id: 01m973eka1zwme4z2qtf9979bn
  text: |-
    ### finish iteration 3 — clean by hand, the engine part is open
    - implement: changed — the text of the tags of tag session is compared with the tag rule
    - test: green — swift test on 05b640ce, 3828 tests in 316 suites passed
    - commit: f9350158 (session-conformance), in the next push
    - review: 0 findings by hand; the card goes to done when the engine part of all its commits is clean
  timestamp: 2026-12-07T01:56:16.833918+00:00
- actor: claude-code
  id: 01m978jp98mgffkb8jmxfjhbka
  text: |-
    ### review — findings (engine part of d8f8d119, 77152f41 and f9350158)
    - range: `review sha aefae278..6cfe1ca5`, all validators, run one time
    - tasks: 42 attempted, 0 failed, 0 skipped. Full range: 4 findings, 13 confirmed, 7 refuted.
    - findings of this card: 1, `Tests/FoundationModelsMultitoolTests/SessionsEditTests.swift:300`. It is in the new section of the description.
    - the check in the code: d8f8d119 adds the test `anUntagHasNoTagRule`, and 77152f41 adds the helper `tags(after:_:of:)`. The two are new in the range, and the statement is true.
    - for the correction: the helper gives only the tags. The test also checks that the endpoint gives no error code, so the helper must give the codes too, or that check is lost. `aStoredTagOutsideTheRuleGoesAway` also changes the title, which the helper cannot do now.
    - not read by the engine, because no validator matches: the golden `sessions.graphql`, which 77152f41 changes
    - next: correct the finding. The card stays in review.

    step: review
    outcome: findings
    evidence: 1 finding — Tests/FoundationModelsMultitoolTests/SessionsEditTests.swift:300
    task: ^6g9brb2
  timestamp: 2026-12-07T03:25:53.832343+00:00
- actor: wballard
  id: 01m988cjacj809qyqgfp37erx4
  text: 'On branch first-sentences-2 (commit a78986db): anUntagHasNoTagRule calls tags(after:_:of:). The helper now also checks that the endpoint gives no error code, at the place of the caller (sourceLocation). aStoredTagOutsideTheRuleGoesAway stays: it also changes and checks the title, which the helper does not do.'
  timestamp: 2026-12-07T12:41:47.596181+00:00
- actor: wballard
  id: 01m988kvpxykpdbjxqdd52dkp7
  text: |-
    ### implement — changed
    - evidence: first-sentences-2 8587145c (merge of origin/main 498be0c5); swift test: 3874 tests in 324 suites passed, with Extras ef3ec29
    - next: review
  timestamp: 2026-12-07T12:45:46.589914+00:00
- actor: claude-code
  id: 01m9892akjyq215z5tdr0m443y
  text: |-
    ### review — clean by hand (a78986db on first-sentences-2 8587145c); the engine part is open
    - evidence: 0 findings in a78986db~1..a78986db. The five rule scripts gave no result on the 14 changed Swift files.
    - earlier finding of 2026-12-06 20:49 (SessionsEditTests.swift:300): corrected. anUntagHasNoTagRule calls tags(after:_:of:) and expects the tags of the tool and of the endpoint. Its box stays checked.
    - verified, the helper: it expects that the endpoint gives no error code, with the messages in the text of the failure. It gives sourceLocation, whose default is the line of the caller, so a failure points to the test that calls it. No caller of the helper expects an error of the endpoint. aStoredTagOutsideTheRuleGoesAway stays, because it also changes the title, which the helper does not do.
    - safe to push: yes.
    - not checked: the engine part. No build and no test ran.
    - next: run the engine review. The card stays in review.
  timestamp: 2026-12-07T12:53:40.594325+00:00
- actor: claude-code
  id: 01m98fk6ab0jt5jqhkymsnpy6k
  text: |-
    ### review — clean (engine part of a78986db)
    - range: `review sha 498be0c5..3d3ce35d`, all validators, run one time
    - tasks: 56 attempted, 0 failed, 0 skipped. Full range: 3 findings, 3 confirmed, 16 refuted.
    - findings of this card: 0.
    - the conditions for done: 0 failed and 0 skipped tasks. The description has no open box. Each commit of the card on main has an engine part with no open finding: d8f8d119, 77152f41 and f9350158 in `aefae278..6cfe1ca5` (its finding `SessionsEditTests.swift:300` is checked and a78986db corrects it), and a78986db in this run. 77c16ef1 is only on the branch extras-macro, it is older, and d8f8d119 has the same change. No branch outside main has a newer commit of this card.
    - the card moved to done.

    step: review
    outcome: clean
    evidence: 0 findings; review sha 498be0c5..3d3ce35d, 56 attempted, 0 failed, 0 skipped
    task: ^6g9brb2
  timestamp: 2026-12-07T14:47:44.715391+00:00
depends_on:
- 01M96VDBJGFGNR04G9EF0WXG25
position_column: done
position_ordinal: ffffffffc380
title: The sessions tool uses the tag rule of Extras, and a stored tag outside the rule can be removed
---
## Why

A stored tag that breaks the tag rule (for example `my tag`, from a start, a configuration or an `index.md`) could never be removed. FoundationModelsExtras origin/main 520d810 and FoundationModelsRouter origin/main 1820b80d correct this: `removeTags` no longer checks the rule. Extras also has the public rule `SessionTagRule` (`validate(_:)`, `isValid(_:)`, `lengthLimit`, `punctuation`).

Start after the macro task (01M96VDBJGFGNR04G9EF0WXG25), because Extras 520d810 can contain the corrected macro (9e82d02) too.

## What

- Delete `requireValidTags`, `maximumTagLength` and `tagPunctuation` in `SessionsToolInput.swift`, and use `SessionTagRule`. `SessionsToolText.tagRule` reads `SessionTagRule.lengthLimit`.
- Check only the tags to add. `untag session` and an `edit session` that leaves out a stored tag outside the rule both work.
- An edit with one value that is not valid still changes nothing.

## Tests

- `aStoredTagOutsideTheRuleChangesNothing` in `SessionsEditTests.swift` expects the old refusal. Change it: the tag `my tag` goes away with `untag session`, with `edit session` and with `updateSession`.
- A tag to add that breaks the rule is refused, with the same text as before, and nothing changes.
- The removal of a tag that the session does not have changes nothing and gives no error. #tool-consistency

## Review Findings (2026-12-06 18:25)

Part by hand, range 77c16ef1~1..77c16ef1. The engine part is open.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:145` (review rule: no text has the number 64 or a copy of the rule) — The guide of `tags` in `TagSession` still has its own copy of the rule: "Each tag has 1 to 64 characters: letters, digits, -, _, : and .". The `tags` field of `TagSessionInput` in the endpoint reads `SessionsToolText.tagRule`. Failure: when Extras changes `SessionTagRule.lengthLimit`, the corrective and the endpoint give the new limit, and the schema of `tag session` tells the model the old limit. Correction: use `"The tags to add. \(SessionsToolText.tagRule)"`. The corrected macro accepts this.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:90` (review rule: no text has a copy of the rule) — `tagRule` reads the limit from Extras, but it has a copy of the punctuation: "-, _, : and .". `SessionTagRule.punctuation` is public. Failure: when Extras adds a character to `punctuation`, the directory accepts it, and each corrective and each description tell the model that it is not permitted. Correction: make the list from `SessionTagRule.punctuation` in a fixed order. The card names only `lengthLimit`.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:147` (the doc comment must agree with the code) — The doc comment of `change(session:with:)` still says "A full list of tags can need two writes, so this function checks the tags of the two before the first one." The commit removed this check. The function now checks no tag, and the directory checks only the tags to add. Failure: a reader trusts a check that is not there, for example when a change puts the removal before the add. Then an edit with a wrong tag to add removes tags before the refusal. Correction: write in the doc comment what the comment in the function says.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:96` (card, What: "`untag session` and an `edit session` that leaves out a stored tag outside the rule both work") — `untag session` cannot remove a stored tag that starts with a hash sign or that has a space at its start or its end, when the call gives the tag as `show session` shows it. `.remove` reads the tags with `SessionsToolInput.tags`, which removes one hash sign and the space around the text. `SessionRecord.decodeFacts` in Router origin/main keeps each tag of `index.md` as it is written. Failure: the `index.md` has the tag "hash sign + urgent". `untag session` with exactly this tag asks the directory to remove `urgent`. The session does not have `urgent`, so there is no error and the tag stays. Correction: compare the given text with the stored tags before the hash sign and the space go away, and add a test with such a stored tag.
- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:99` (review rule: an edit that keeps a wrong stored tag and adds a correct one does not fail because of the old tag) — `.replace` has the same cause. `my tag` in the list is equal to the stored tag, so this edit works. But for the stored tag "hash sign + my tag", or `my tag` with a space at its end, the reader gives `my tag`, which is not equal to the stored tag. Failure: `edit session` or `updateSession` with the list "hash sign + my tag", `new` puts `my tag` in the tags to add. `addTags` refuses the call with "my tag" in tags is not a valid tag, and `new` is not added. Correction: a given text that is equal to a stored tag keeps that tag. Add a test for an edit that keeps `my tag` and adds `new`, and one for a stored tag with the hash sign. No test has an edit that keeps a wrong stored tag.

## Review Findings (2026-12-06 19:30)

Part by hand, ranges d8f8d119~1..d8f8d119 and 77152f41~1..77152f41. The lines are those of 77152f41. The engine part is open.

- [x] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:160` (a correction must have a test that fails without it) — No test reads the text of `tags` of `tag session`. This is the correction of the first finding of iteration 1. `sessions.graphql` has only the text of the endpoint, and `sessions-shared-parameters.txt` has only the text of `add session`, the first operation with `tags`. `ToolParameterDescriptionTests` finds only an empty text. Failure: put the old literal with "1 to 64 characters" back, or write only "The tags to add." Each test still passes, and the verb `tag session` tells the model an old rule or no rule. Correction: a test that expects that the description of `tags` in `TagSession.parameterMetadata` contains `SessionsToolText.tagRule`, as `aConstantDescriptionIsInTheSchema` does for `PinSession`.

## Review Findings (2026-12-06 20:49)

> Scope: the engine part, `review sha aefae278..6cfe1ca5`, run one time: 42 tasks attempted, 0 failed, 0 skipped. The engine reviewed only the lines that the range added or modified. The commits of this card in the range are d8f8d119, 77152f41 and f9350158. The lines are those of 6cfe1ca5.

- [x] `Tests/FoundationModelsMultitoolTests/SessionsEditTests.swift:300` `reuse/reuse` — The new test `anUntagHasNoTagRule` repeats by hand the tool call and the endpoint mutation that the `tags(after:_:of:)` helper, added in this same change, already performs. Two copies of the same run-tool-then-run-mutation sequence will drift apart when one of them is fixed. Rewrite `anUntagHasNoTagRule` to call `Self.tags(after: ("untag session", "untagSession"), ["my tag", "not here"], of: ["my tag", "kept"])`, then assert the returned sets and the endpoint error codes. Consider the same change for `aStoredTagOutsideTheRuleGoesAway`, if its shape fits the helper.