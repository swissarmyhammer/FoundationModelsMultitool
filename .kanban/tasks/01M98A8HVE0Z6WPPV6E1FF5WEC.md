---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98ad3nd2kv4jgvv56k9mawb
  text: 'The git lists are one of the places for the Extras cursor form and INVALID_CURSOR: tools.git.log (commits) and tools.git.commit (files) give `nextCursor` and take `cursor` (branch log-skip, card 01M977X9QNC5DKNCXR9WR2QBRD). Today the cursor text is `<sha>:<skip>` (Capabilities/Git/GitPageCursor.swift), and a bad cursor or a limit below 1 is a `correction` text in the result.'
  timestamp: 2026-12-07T13:17:02.509618+00:00
position_column: todo
position_ordinal: 9f80
title: Each list and search of the Multitool endpoints gives a Page of 10 with first and after
---
## Why
- Order of the user (2026-12-07): each list and each search gives pages of 10. In the tool: `limit` and `cursor`. In the endpoint: `first` (default 10) and `after`. The result type is `<Noun>Page` with `items` and `nextCursor`. The cursor has the one form of FoundationModelsExtras. A bad cursor gives `INVALID_CURSOR`, and a bad count gives one code. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, the paragraph after the first one.
- Source: the pagination audit of 2026-12-07 on Multitool 80cbc5be, 34 rows. Each row is verified on origin/main 4dca9278 (the files of the rows did not change since 80cbc5be).
- This card is the ENDPOINT side. The tool side is card 01M988B2M8R3ZCWRV2Z9W21DQJ.

## Blocker
- FoundationModelsExtras has no page type, no page cursor and no default page size on origin/main. This card waits for the Extras card of the one cursor form. Its id comes later: the main session writes it here.

## The rules for each endpoint row
- `first` is optional, default 10. `after` is the cursor of Extras: the id of the last item and its order value, not a place number.
- The result is `<Noun>Page` with the real fields `items` and `nextCursor`. An old name (`sessions`, `results`) stays as an alias (contract rule 3).
- A bad cursor gives `INVALID_CURSOR`. A cursor whose item is gone also gives `INVALID_CURSOR`. A bad count gives the one code of Extras, never a clamp.
- With no `first`, no field gives each item.

## The 34 rows
Paths are below `Sources/FoundationModelsMultitool/`. The number is the row of the audit. "Endpoint" rows are the work of this card. "Tool" rows are on 01M988B2M8R3ZCWRV2Z9W21DQJ. A tool verb with no endpoint gets its endpoint page on the card of that endpoint.
- 1 Tool `list sessions`: what fits the text budget; id cursor. `Capabilities/Sessions/SessionsToolOperations.swift:23-107`; `SessionsToolPageText.swift:131-156`; `SessionsVisibility.swift:72-87`.
- 2 Tool `search sessions`: 20, no cursor. `Capabilities/Sessions/SessionsToolSearchOperation.swift:59-116`; `SessionSearchRequestReader.swift:80`, `:105`.
- 3 Tool `list external sessions`: text budget; place cursor of the host. `Capabilities/Sessions/SessionsToolExternalOperations.swift:184-250`, `:515-523`, `:721-732`, `:821`.
- 4 Tool `read inbox`: each unread message. `Capabilities/Sessions/SessionsToolOperations.swift:194-217`.
- 7 Endpoint `Query.sessions(filter:)`: each item, `filter.limit`, no cursor. `Capabilities/Sessions/SessionsGraphSchema.swift:66-71`, `:401-409`, `:607-608`. Its filter changes on 01M974KAJK61GNCH94T5AQ3YH1.
- 8 Endpoint `Query.sessionPage(filter:after:)`: size from `filter.limit`, items in `sessions`, oldest first (the tool is newest first), a gone cursor stays valid. `Capabilities/Sessions/SessionsGraphPages.swift:54-65`, `:79-84`, `:106-132`; `SessionsGraph.swift:154`. The main session decides if `sessions` itself becomes the page and `sessionPage` becomes an alias.
- 9 Endpoint `Query.searchSessions`: 20, `results`, place cursor of the host. `Capabilities/Sessions/SessionsGraphSearch.swift:23-53`, `:261-303`, `:404-415`; `SessionTranscriptSearcher.swift:35-67`.
- 10 Endpoint `SessionSearchConnection.externalSessions`: at most 20, first page only. `Capabilities/Sessions/SessionTranscriptSearcher.swift:252`; `SessionsGraphSearch.swift:412-415`.
- 11 Endpoint `Query.externalSessions`: each item, items in `sessions`, place cursor of the host. `Capabilities/Sessions/SessionsGraphExternal.swift:43-70`, `:308-337`, `:618-638`, `:804-820`.
- 12 Endpoint `Query.inbox(sessionId:limit:)`: `limit`, no cursor. `Capabilities/Sessions/SessionsGraphSchema.swift:105-116`, `:425-434`.
- 13 Endpoint `Query.pinnedSessions`: each item. `Capabilities/Sessions/SessionsGraphUsage.swift:35-40`, `:92-97`.
- 14 Endpoint `Query.recentSessions(limit:)`: `limit`, no cursor. `Capabilities/Sessions/SessionsGraphUsage.swift:74-83`, `:113-121`.
- 15 Endpoint `Query.unreadableFolders`: each item. `Capabilities/Sessions/SessionsGraphUsage.swift:54-59`, `:102-108`.
- 16 Endpoint `Session.children`: each item. `Capabilities/Sessions/SessionsGraphSchema.swift:170-173`, `:514`.
- 18 Tool `list mcp servers`: each item. `Capabilities/MCP/Registry/MCPServersToolOperations.swift:73-94`.
- 19 Endpoint `Query.mcpServers`: each item. `Capabilities/MCP/Registry/MCPServersGraph.swift:204-206`; `MCPServersGraphSchema.swift:53`.
- 20 Endpoint `Query.checkpoints(sessionId:)`: each item. `Capabilities/Snapshots/SnapshotsGraphSchema.swift:217-221`, `:370-373`.
- 21 Tool `tools.snapshots.list`: each item. `Capabilities/Snapshots/ListSnapshots.swift:51-55`, `:78`.
- 22 Endpoint `Query.files(path:)`: each item of the tree. `Capabilities/Files/FilesGraphSchema.swift:226-237`, `:463-476`.
- 23 Endpoint `Query.diffs`: each changed file. `Capabilities/Files/FilesGraphSchema.swift:333-335`, `:438-443`.
- 24 Endpoint `Query.glob`: cap 10000 with `capped`. `Capabilities/Files/FilesGraphSearch.swift:70-79`, `:132-137`, `:180-193`; `GlobEngine.swift:91`, `:151-154`.
- 25 Endpoint `Query.grep`: each match. `Capabilities/Files/FilesGraphSearch.swift:90-100`, `:162-171`, `:199-213`.
- 26 Tool `tools.files.glob`: cap 10000. `Capabilities/Files/Glob.swift:36-90`, `:174`.
- 27 Tool `tools.files.grep`: each match. `Capabilities/Files/Grep.swift:37-132`, `:230`.
- 28 Tool `tools.files.list`: each entry. `Capabilities/Files/List.swift:27-45`, `:106`, `:143`. Its field comes on the files card.
- 29 Tool `tools.git.log`: 20, maximum 200. `Capabilities/Git/Log.swift:30-63`, `:120-157`, `:240`. Endpoint on the git card.
- 30 Tool `tools.git.commit`, its files: cap 200. `Capabilities/Git/Commit.swift:107-125`, `:170`, `:251`. Endpoint on the git card.
- 31 Tool `tools.git.status`: each item. `Capabilities/Git/Status.swift:45-80`, `:146`. Endpoint on the git card.
- 32 Tool `tools.git.branches`: each item. `Capabilities/Git/Branches.swift:46-61`, `:136`. Endpoint on the git card.
- 33 Tool `tools.git.changes`: each item. `Capabilities/Git/Changes.swift:90-113`, `:385`. Endpoint on the git card.
- 34 Tool `tools.shell.grepHistory`: 10, no cursor. `Capabilities/Shell/GrepHistory.swift:39-60`, `:92-104`, `:123-146`, `:189`; `Shell/ShellState.swift:756`, `:782` (the audit gave `:784`; the constant is at `:756`). Endpoint on the shell card.
- 35 Tool `tools.web.search`: the count of the provider, no cursor. `Capabilities/Web/Search.swift:26-79`, `:86-87`, `:124-150`, `:220`; `Web/Providers/SearchProviderAdapter.swift:230`, `:276`. Endpoint on the web card.
- 36 Tool `tools.environment.variables`: each item. `Capabilities/Environment/Variables.swift:34-71`, `:103-112`, `:173`. Endpoint on the environment card.
- 37 Tool `searchTools` (discovery): each entry. `Discovery/SearchToolsTool.swift:9-25`, `:199-208`, `:286-306`. No endpoint.

## Open points for the main session
- Rows 13, 15, 16 and 23 are short lists. The contract states no exception for a short list. The main session decides.
- Rows 9 and 11 use a place cursor that FoundationModelsACPAgent makes (`Sources/FoundationModelsACPAgent/Search/AgentTranscriptSearcher.swift`, the external session index). The Extras cursor form needs a change there too.
- Card 01M96RTSA310CA972S1P0JA6SB says "with no `first`, all the items" and "`first` is required" for the search. The order of 2026-12-07 replaces that: default 10.

## Siblings that read this
- TestudoApp: `Sources/TestudoKit/Library/SessionLibrary.swift`, `TranscriptSearch.swift`, `SessionLists.swift`, `ExternalSessions.swift`, `MCPServerLibrary.swift`, `FileLibrary.swift`, `TimelineLibrary.swift`, `Tests/TestudoKitTests/SessionLibraryPageTests.swift`, `FakeSessionsServer.swift`. A caller that sends no `first` gets 10 items after this change.
- SnapshotViewKit: `Sources/SnapshotViewKit/Model/TimelineDocuments.swift`.
- AgentViewKit: `Sources/AgentViewKit/Thread/TranscriptSearchHits.swift`.
- FoundationModelsACPAgent: the back ends of rows 9 and 11.

## Work
- [ ] Wait for the Extras card of the cursor form. Write its id here.
- [ ] Send the open points to the main session. Wait for the answer.
- [ ] Change each endpoint row (7 to 16, 19, 20, 22 to 25) to the page form.
- [ ] Tell the main session which sibling callers send no `first`, before the push.

## Acceptance
- [ ] Each endpoint row has `first` (default 10) and `after`, and gives `<Noun>Page` with `items` and `nextCursor`.
- [ ] Each test covers: the default 10, a given count, the next page, a new item between two calls, a gone cursor (`INVALID_CURSOR`), a bad cursor (`INVALID_CURSOR`), and a bad count (the one code).
- [ ] The conformance check of Extras passes for each list and search.
- [ ] The golden SDL files and the descriptions say the rule.