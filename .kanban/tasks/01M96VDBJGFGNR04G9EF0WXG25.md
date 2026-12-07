---
assignees:
- claude-code
position_column: todo
position_ordinal: 8c80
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