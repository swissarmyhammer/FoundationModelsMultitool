---
assignees:
- claude-code
depends_on:
- 01M96VDBJGFGNR04G9EF0WXG25
position_column: todo
position_ordinal: '8e80'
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