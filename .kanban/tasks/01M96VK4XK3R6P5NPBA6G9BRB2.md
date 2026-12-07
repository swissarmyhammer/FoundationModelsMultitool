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
depends_on:
- 01M96VDBJGFGNR04G9EF0WXG25
position_column: review
position_ordinal: 8c80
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

- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolChangeOperations.swift:145` (review rule: no text has the number 64 or a copy of the rule) — The guide of `tags` in `TagSession` still has its own copy of the rule: "Each tag has 1 to 64 characters: letters, digits, -, _, : and .". The `tags` field of `TagSessionInput` in the endpoint reads `SessionsToolText.tagRule`. Failure: when Extras changes `SessionTagRule.lengthLimit`, the corrective and the endpoint give the new limit, and the schema of `tag session` tells the model the old limit. Correction: use `"The tags to add. \(SessionsToolText.tagRule)"`. The corrected macro accepts this.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolText.swift:90` (review rule: no text has a copy of the rule) — `tagRule` reads the limit from Extras, but it has a copy of the punctuation: "-, _, : and .". `SessionTagRule.punctuation` is public. Failure: when Extras adds a character to `punctuation`, the directory accepts it, and each corrective and each description tell the model that it is not permitted. Correction: make the list from `SessionTagRule.punctuation` in a fixed order. The card names only `lengthLimit`.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:147` (the doc comment must agree with the code) — The doc comment of `change(session:with:)` still says "A full list of tags can need two writes, so this function checks the tags of the two before the first one." The commit removed this check. The function now checks no tag, and the directory checks only the tags to add. Failure: a reader trusts a check that is not there, for example when a change puts the removal before the add. Then an edit with a wrong tag to add removes tags before the refusal. Correction: write in the doc comment what the comment in the function says.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:96` (card, What: "`untag session` and an `edit session` that leaves out a stored tag outside the rule both work") — `untag session` cannot remove a stored tag that starts with a hash sign or that has a space at its start or its end, when the call gives the tag as `show session` shows it. `.remove` reads the tags with `SessionsToolInput.tags`, which removes one hash sign and the space around the text. `SessionRecord.decodeFacts` in Router origin/main keeps each tag of `index.md` as it is written. Failure: the `index.md` has the tag "hash sign + urgent". `untag session` with exactly this tag asks the directory to remove `urgent`. The session does not have `urgent`, so there is no error and the tag stays. Correction: compare the given text with the stored tags before the hash sign and the space go away, and add a test with such a stored tag.
- [ ] `Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolEditOperation.swift:99` (review rule: an edit that keeps a wrong stored tag and adds a correct one does not fail because of the old tag) — `.replace` has the same cause. `my tag` in the list is equal to the stored tag, so this edit works. But for the stored tag "hash sign + my tag", or `my tag` with a space at its end, the reader gives `my tag`, which is not equal to the stored tag. Failure: `edit session` or `updateSession` with the list "hash sign + my tag", `new` puts `my tag` in the tags to add. `addTags` refuses the call with "my tag" in tags is not a valid tag, and `new` is not added. Correction: a given text that is equal to a stored tag keeps that tag. Add a test for an edit that keeps `my tag` and adds `new`, and one for a stored tag with the hash sign. No test has an edit that keeps a wrong stored tag.