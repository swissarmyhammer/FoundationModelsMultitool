---
assignees:
- claude-code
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