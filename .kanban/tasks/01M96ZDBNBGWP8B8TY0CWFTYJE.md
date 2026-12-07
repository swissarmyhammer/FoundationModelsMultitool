---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m971m81jfyt1aag443p5ds4h
  text: |-
    ### The card must remove the cause at its root (2026-12-06)
    Five reviews of ^hgthdmr found the same cause in another place each time, because each step of the reader tests for a blank key by itself. The last one: a blank op next to a wrapper, {"op": "", "arguments": {"op": "rename session", ...}}, hides the full call.
    - Proposed form: the first step of the one function removes each key with no value from the payload, at the top and in the wrapper, before another step reads a key. The later steps then cannot see a blank key, and they have no test for it.
    - An operation where an empty text has a meaning (for example to remove a title) must be named in its descriptor, and the first step keeps the key there. Make the list of these parameters first.
    - The order of the steps is: read the JSON text, remove the blank keys, take the payload out of the wrapper, remove the blank keys of the payload, choose the op, read the parameters.
    - Extras has OperationResolver.unwrappingArguments(_:). If the first step belongs there, send the coordinator the signature before code.
    - ^hgthdmr waits for this card.
  timestamp: 2026-12-07T01:24:24.754416+00:00
- actor: claude-code
  id: 01m972wr10g3at30tf6ddby1sa
  text: |-
    ### Two cases of ^hgthdmr that this card must correct (2026-12-06)
    A reviewer ran many calls through a copy of the reader (SessionsPayloadReader.swift at 8a8e2327). These two groups have faults, and they are good input for the table test:
    - Line 81: a blank op next to a wrapper. {"op": "", "arguments": {"op": "rename session", ...}} gives "No operation is named", but the same call with no outer op runs. 7680 of 8415 calls failed.
    - Line 87: a call with no op where a blank spelling is there and no single operation fits. {"ID": null, "id": "x"} gives the list of all operations, and not the list of the operations that fit. No wrong operation runs; only the text is worse.
    The other groups had no fault: a blank op in the same payload, an op with a blank spelling of a parameter, and no op with one operation that fits.
  timestamp: 2026-12-07T01:46:31.840206+00:00
position_column: todo
position_ordinal: 8c80
title: One function reads the spellings of a parameter, in code mode and in each tool
---
## Why

In code mode, a key with no value hides another spelling of the same parameter that has a value. `ToolInvoker.swift:213` changes and checks the payload before the tool gets it. Example: `tools.sessions.addSession({ message: "go", tags: "", Tags: ["new"] })` starts a session with no tag and gives no message. `renameSession({ id, title: null, Title: "y" })` is refused, but `{ id, Title: "y" }` works. The code is shared by all tools. It was found in the fourth review of ^hgthdmr. The coordinator decided that it is a card of its own (2026-12-06).

## What

One rule for all tools:

- A key with no value never hides another spelling of the same parameter that has a value.
- Two spellings of one parameter that both have a value and differ give an error that names the two. There is never a silent choice. Two spellings with the same value are accepted.
- What "no value" means is defined one time: null and a text with only space. An empty list is a value. Look at each parameter where an empty text has a meaning, and record it.

The rule is ONE function. `ToolInvoker` and the reader of the `sessions` tool (`SessionsPayloadReader`, a0368afa) use the same one. The reader takes the first value today when two values differ, so this changes there too.

## Design first

Examine if the function belongs in FoundationModelsExtras beside `OperationResolver.unwrappingArguments(_:)`. If yes, send the coordinator the signature and the rule before code, and Extras makes it. Examine also the GraphQL endpoints: what does the toolkit do with two aliases of one argument?

## Tests

- A table over each parameter of each tool, made from the descriptors, in code mode and in a direct call: a blank main name with a value in another spelling, the opposite, two equal values, and two different values.
- The table finds a new tool with no change of the test.
- A normal call gives the same result as before. #tool-consistency