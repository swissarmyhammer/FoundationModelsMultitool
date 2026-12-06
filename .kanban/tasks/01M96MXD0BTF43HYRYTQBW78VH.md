---
comments:
- actor: claude-code
  id: 01m96p0xq9v8rgn10n6p6mc8md
  text: |-
    ### design — sent to the coordinator (2026-12-06)
    1. Port: a new optional public protocol `SessionTranscriptMessageSource` with `messages(of session: ULID) async throws -> [SessionTranscriptMessage]` and `messages(ofExternal:)` that gives nil by default. `SessionTranscriptMessage` has number, entryID, kind (user, agent, message, tool, plan, thought, compaction), author, date, title and the full text. `SessionsTool.init` and `SessionsGraph.endpoint` get a last parameter `messageSource` with the default nil. The name `SessionTranscriptReader` is used in Extras, so do not use it. This package does the page, the thoughts filter and the cut, one time for the tool and the endpoint. With no port: a correction that names `export session` in the tool, and `MISSING_MESSAGE_SOURCE` in the endpoint. A host error gives `READ_FAILED`.
    2. Endpoint: `Session.messages(offset: Int = 1, limit: Int = 20, thoughts: Boolean = false): TranscriptMessagePage!`, with the aliases `transcript` and `read`. The page has `messages`, `nextOffset` (null at the end) and `lastNumber`. `TranscriptMessage` has number, entryId, kind, author, at, title, text, isCut and textLength. `thoughts` has the alias `includeThoughts`. Do not add `first` to `limit`: a call with no op and only `first` must still run `list external sessions`.
    3. Limits: 20 by default, 50 at most, a cut at 8192 characters with a mark. A call with `limit: 1` is never cut.
    4. Number rule: the position, from 1, among the entries of the merge whose kind is not `.unknown`. The server has private records in the same list, so the raw position is not the same in the app. The thoughts option does not change the numbers. One public function of FoundationModelsACP must own the rule.
    5. `read external session`: `offset` selects messages when the host can count them. `limit` with no `offset` continues to mean turns. `offset` together with `fromTurn` or `turns` gives a correction.
    6. `SessionSearchHit` gets `messageNumber: Int?`, last, with the default nil.
    - next: wait for the answer of the coordinator and for the merge of the branch session-catalog
  timestamp: 2026-12-06T22:01:37.257403+00:00
- actor: claude-code
  id: 01m96p3xey0egptrgc737etx3c
  text: |-
    ### design — the answer of the coordinator (2026-12-06)
    - Points 1, 2, 4, 5 and 6 of the design are accepted. FoundationModelsACP will own the number rule. Until it has the function, write the rule in one function here, with a test, so that it moves and is not copied.
    - Point 3 is replaced. No limit, size or count without a named source. `limit` uses `SessionsToolInput.listLimit`, with `SessionsToolInput.maximumListLimit` and the default of the list of sessions. Write no new literal.
    - No cut of a message. The package has no shared output budget for each tool (`ToolContentRenderer.defaultRenderBudget` is only for MCP results, and `ResultRendererLimits` is only for `runCode`). The tool and the endpoint give each message in full. Thus `isCut` and `textLength` are not necessary.
    - next: implement after the merge of the branch session-catalog
  timestamp: 2026-12-06T22:03:15.294686+00:00
position_column: doing
position_ordinal: '9980'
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