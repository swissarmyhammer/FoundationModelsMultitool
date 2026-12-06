---
position_column: todo
position_ordinal: '8780'
title: 'Session catalog 7: read session, where a line is a message'
---
## Context

A session is a catalog noun, and the unit of its transcript is the message (decisions of the user, 2026-12-06). Read the sections 'The session' and 'The transcript of a session' of `TestudoApp/features/catalog-contract.md`. Today the tool cannot read a transcript of its own server: a model must use `export session` and then the file tools, which count text lines. `read external session` counts turns (`fromTurn`, `turns`). The read of a file is `Capabilities/Files/Read.swift`, with `offset` and `limit`.

## What

- The unit (decision of the user, 2026-12-06): a message is one entry of `SessionMergeEngine` of FoundationModelsACP, in ACP format after the merge of the stream. Its stable id is the ACP id of the entry. The number of a message is its position in the ordered list of the entries.

- `read session` in the tool: `id` (optional: the session of the caller), `offset` (the first message, from 1; the default is 1), `limit` (the most messages; choose the default and the maximum, and say them), and the option to include the thoughts, as `export session` has it. The names and the aliases of `offset` and `limit` are those of the read of a file.
- The answer gives each message with its number, its kind, its author and its date, then the number of the next message, or that the transcript ends. A very long message is cut in the answer with a clear mark, and the caller can ask for that one message in full.
- Endpoint: a field of `Session` with the same arguments and the same aliases, which gives a page of messages. Choose the name with the alias rules of the contract (for example `messages`), and say it in the task.
- The host gives the messages through a port (the transcript is in FoundationModelsACPAgent). The message numbers are those of the search items of FoundationModelsACP (its task 'Session search: one search item for each message'), so a search hit and a read name the same message with the same number. Agree the number rule with that task through the coordinator (session `swissarmyhammer-92`).
- `read external session`: accept `offset` and `limit` in messages too, if the host can count the messages of an external session; `fromTurn` and `turns` stay.
- The access rules of a session apply to the read.

## Design first

Send the coordinator the port shape, the field name of the endpoint, the limits, and the number rule, before code. Continue with your recommendation.

## Tests

- A read of a range gives exactly those messages with their numbers.
- The stream parts of one agent response are one message (the user: 'what you combine into a thought or agent response, the final is one message'). Two responses with a tool call between them are two messages.
- The tool and the endpoint give the same messages for the same arguments.
- A viewer that cannot see the session gets the same refusal as for `show session`. #tool-consistency