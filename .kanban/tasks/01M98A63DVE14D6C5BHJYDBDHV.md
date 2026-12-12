---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n25hp090zmh4jz06f06ny3
  text: 'Closed by the sweep (2026-12-12), OBSOLETE: SessionsConformanceTests "the group sessions and the tool conform to the group check" covers the whole tool; score is gone; the search page has items, unknownKeys, nextCursor with default 10; read external session is exposure: .graphQL. The one open item (read inbox known issue, SessionsConformanceTests.swift:35) moved to card 7pwgsht.'
  timestamp: 2026-12-12T12:03:13.728982+00:00
position_column: done
position_ordinal: fffffffffffa80
title: 'The sessions tool and its endpoint: the missing field and the differences'
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A mutation refuses a viewer with the trust `external`. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one.
- Source: the audit of 2026-12-07 on Multitool 80cbc5be. Each row below is verified on origin/main 4dca9278. Paths are below `Sources/FoundationModelsMultitool/Capabilities/Sessions/`.
- For each difference, the card names the two sides. The main session decides which side changes, unless the contract decides it.

## Missing
- `read external session`. Tool: `SessionsToolExternalOperations.swift:294`, with `source`, `id`, `fromTurn`, `turns`, `offset`, `entry`, `limit`. Endpoint: no query and no mutation. Only `Subscription.externalSessionUpdates(source:id:)` (`Tests/FoundationModelsMultitoolTests/Goldens/sessions.graphql:1373`), which gives raw entries in batches, with no turns, no messages and no page. With the order "All verbs" a subscription is not the same work: a query with the parameters of the tool is necessary. Design first.

## Different
- `read inbox`. Tool: marks the messages read (`SessionsToolOperations.swift:213`). Endpoint: `Query.inbox(sessionId:limit:)` does not mark them (`SessionsGraphSchema.swift:113`), and its text says "only the session itself reads its inbox" (`:431-433`). No mutation marks a message read. The write part has no field. The main session decides: a mutation that reads and marks, or another change.
- `search sessions`. Tool: `SessionsToolSearchOperation.swift:59`. Endpoint: `Query.searchSessions` (`SessionsGraphSearch.swift:276`).
  - The tool has no `cursor`; the endpoint has `after`. The contract decides: the tool gets `cursor`.
  - `session` is only in the endpoint, and no stated exception names it. The main session decides.
  - The default is 20 on the two sides (`SessionSearchRequestReader.swift:80`, `SessionsGraphSearch.swift:292`). The contract decides: 10.
  - `SessionSearchConnection` has `results` (`SessionsGraphSearch.swift:406`; `items` is only an alias, `SessionsGraph.swift:155`). The contract decides: `items`.
  - Each result has `score` (`SessionsGraphSearch.swift:374`, `:388`). The contract forbids it. No `unknownKeys`. The contract decides.
  - The page parts (count, cursor, `items`) are done on the endpoint pages card and on 01M96RTSA310CA972S1P0JA6SB. This card does `session`, `score` and `unknownKeys`.
- `list sessions`. Flat parameters against `filter: SessionFilter`, `agent` against `agentId`, `parent` against `parentId`, `startedBy` against `startedById`, and the pages in `sessionPage`. This is the work of card 01M974KAJK61GNCH94T5AQ3YH1. It is not on this card.
- `export session`. Tool: `SessionsToolExportOperation.swift:44`, with `id`, `format`, `thoughts`, `path`, `replace`; it writes a file and gives its path, line count and title. Endpoint: no root field; `Session.export(format:thoughts:)` (`SessionsGraphSchema.swift:533`) gives the text and writes no file. The main session decides.
- `send message`. `fromSession` is only in the endpoint (`SessionsGraphMutations.swift:91`; tool `SessionsToolMessageOperations.swift:30`). No stated exception names it. The main session decides: a stated exception (contract rule 4) or a change.
- `reply message`. `sessionId` is only in the endpoint (`SessionsGraphMutations.swift:94`; tool `SessionsToolMessageOperations.swift:72`). The same decision.
- `share session`. Tool: flat `id`, `thoughts`, `toolOutput`, `anyoneWithLink` (`SessionsToolShareOperations.swift:52`). Endpoint: `id` and the object `options { includeThoughts includeToolOutput anyoneWithLink }` (`SessionsGraphMutations.swift:98`). The main session decides.
- The conformance test `Tests/FoundationModelsMultitoolTests/SessionsConformanceTests.swift:72` compares only list, show, add, edit and remove. It does not compare the 22 other operations.

## Siblings that read this
- TestudoApp: `Sources/TestudoKit/Library/TranscriptSearch.swift`, `SessionLibrary.swift`, `SessionLists.swift` (inbox), `ExternalSessions.swift`, `Libraries+Connection.swift`, `Sources/TestudoKit/Chat/SessionMentions.swift`, `Sources/TestudoKit/State/AppModel+ExternalSessions.swift`, `Tests/TestudoKitTests/FakeSessionsServer.swift`, `IntegrationTests/Tests/IntegrationTests/TranscriptSearchIntegrationTests.swift`.
- AgentViewKit: `Sources/AgentViewKit/Thread/TranscriptSearchHits.swift`.
- FoundationModelsACPAgent: `Sources/FoundationModelsACPAgent/Search/AgentTranscriptSearcher.swift` (the back end of the search).

## Work
- [ ] Send the decisions to the main session: `read external session`, `read inbox`, `export session`, `session`, `fromSession`, `sessionId`, `share session`. Wait for the answer.
- [ ] Add the query of `read external session`.
- [ ] Make each decided change on the decided side.
- [ ] Remove `score` and add `unknownKeys` in the search, as the contract says.
- [ ] Extend the conformance test to each of the 27 operations, with each stated exception and its reason.
- [ ] Tell the main session which sibling files change, before the push.

## Acceptance
- [ ] Each operation of the `sessions` tool has a field with the same parameter names, the same aliases and the same result, or a stated exception with its reason.
- [ ] A test fails when a new operation has no field.
- [ ] Each mutation refuses a viewer with the trust `external`.
- [ ] The siblings above build on the new names before the push.