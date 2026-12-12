---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bnjq333fpp45nx9bs5dzm3
  text: |-
    HELP CARD: the SESSIONS half only (items 3-4). The mcpServers half is on ^adk1n1x. This card also takes ^98VZN (session search has one port) and ^AP8SJ (remove the first search port). START it after the op-descriptor lane is on main (new registry and Extras pins). Branch `help/01M9BN4Z`.
    Files: Capabilities/Sessions/SessionsGraphSearch.swift, SessionQueryRequestReader.swift, SessionsToolSearchOperation.swift, SessionSearchQueryParser.swift (it goes), SessionTranscriptSearcher.swift (the first port goes), and their tests.
    Acceptance:
    - A query error is the registry's SearchQueryError code, not SessionsRefusal(.invalidQuery). INVALID_CURSOR and SEARCH_FAILED are the shared codes.
    - There is one search port, and the older parser is gone.
    - The ranking order comes from the shared search, and the result gives `total` (nil only where a count is costly, named).
    - Each breaking code or field is listed for ACPAgent and TestudoApp.
  timestamp: 2026-12-08T20:30:03.875204+00:00
- actor: claude-code
  id: 01m9bsaa06agkqpwn41ccsg3qz
  text: |-
    SPLIT, proposed by the registry. The card as written breaks ACPAgent main: `CatalogContext.transcriptSearcher` is `any SessionTranscriptSearcher`, the port this card removes. The folder order is TestudoApp's "In This Folder / Other Folders", so it is not a misfit. SEARCH_FAILED is our own code.
    - Part A (no break, started on help/01M9BN4Z): a bad query passes the registry's SearchQueryError through; a bad cursor gives PageError.invalidCursor; SEARCH_FAILED stays for a host failure; an optional `total` (default nil) is added on SessionQueryPage and on the connection.
    - Part B (an ordered break): ACPAgent first moves to `any SessionQuerySearcher` and fills `total`. Then the first port, its parser and its date order go (with ^98VZN and ^AP8SJ). This waits for the coordinator's order.
    - Part C (the user decides): keep the folder order or not.
  timestamp: 2026-12-08T21:35:22.630677+00:00
- actor: claude-code
  id: 01m9bxsv207842zt7h4k59t3ak
  text: |-
    ORDERED by the coordinator: Part B and the session search Trash rename are ONE break, in this order.
    (a) ACPAgent, after its lane K: the index gives the key `trashed` and drops its own `not:archived`; `CatalogContext.transcriptSearcher` becomes `any SessionQuerySearcher` and fills `total`.
    (b) Multitool: ONE commit on the registry's help branch. The rename: `trashed` / `includeTrashed`, `is:trashed`, `searchSessions(trashed:)`, with no alias. Plus the removal of the first port (SessionTranscriptSearcher), its parser and its order by date.
    (c) TestudoApp: its `searchSessions` document, at the same Multitool pin.
    Part C: the folder order stays. The registry sends ACPAgent and TestudoApp their lines. Part A merges as it is, after the session Trash lane.
  timestamp: 2026-12-08T22:53:45.920564+00:00
- actor: claude-code
  id: 01m9bxt29qwxp74x2wxc1dwaj5
  text: |-
    The exact lines, from the registry, for the ordered break. There is no alias for `archived` at any step.
    1. ACPAgent, AFTER ITS LANE K:
    - its transcript index gives the key `trashed` (the registry's `SearchMetadata.Key.trashed`) in place of `archived` (TranscriptSessionMetadata.swift:117 and :139);
    - it drops its own default `not:archived` (TranscriptSearchIndex.swift:177), because the registry default `not:trashed` covers it;
    - it types `CatalogContext.transcriptSearcher` as `any SessionQuerySearcher` (CatalogContext.swift:150) and fills `SessionQueryPage.total` from the registry's `SearchPage.total`.
    2. THEN Multitool, at ONE pin move:
    - the Trash names of the sessions search (`is:trashed`, `trashed` / `includeTrashed`, and no `archived` argument);
    - the removal of `SessionTranscriptSearcher`, `SessionSearchQueryParser` and the order by date;
    - done by the registry session on its branch, as its own commit, when ordered.
    3. TestudoApp, AT THAT MULTITOOL PIN: its search document drops `searchSessions(archived:)` (TranscriptSearch.swift:302-303).
    KEEP: the preferred-folder order (Part C).
    Part A (d8445d52 + 752cc8e7) merges alone, with none of this.
  timestamp: 2026-12-08T22:53:53.335908+00:00
- actor: claude-code
  id: 01m9ch97e2k4x3gr4s49cf91n8
  text: Part A is DONE on main cfc7e870 (registry pin 9447702; full run 4659 tests). The card stays OPEN for Part B and the Trash names of the search, which wait for ACPAgent's step (a) (the ordered break above).
  timestamp: 2026-12-09T04:34:13.058583+00:00
- actor: wballard
  id: 01m9e6pk35gc2yttsffq9r2nhc
  text: Part B step (b) is ready on branch sessions-search-b2 672b8cc1 (full run 4962, review PASS). Waits for ACPAgent's ready (its card v0rqqsr).
  timestamp: 2026-12-09T20:07:45.509175+00:00
- actor: wballard
  id: 01m9fzqfar33g83ghh36jc3s5r
  text: 'B2 branch sessions-search-b2 at 70adb236 (on main b14094f2; full run 5257; review PASS): no GraphQL aliases; SessionQueryPage.total counts sessions; SessionSearchHit.matchedKeys. Sent ACPAgent the full id and its lines. Merges to main when ACPAgent says ready.'
  timestamp: 2026-12-10T12:44:23.256817+00:00
- actor: wballard
  id: 01m9g4r1e5567symjknq6rydh3
  text: 'Done on main f516027b (full run 5301 tests; reviews PASS): searchSessions(query:, filter:, folder:, session:, trashed: Boolean = false, first: Int = 10, after:) with items, total (counts sessions) and matchedKeys; the first search port, its parser and its date order are gone; no GraphQL aliases; sessions endpoint version 6. ACPAgent''s side: lane/cursor-b2 8bec4e69.'
  timestamp: 2026-12-10T14:12:04.677607+00:00
position_column: done
position_ordinal: ffffffffffba80
title: 'Search audit: mcpServers and sessions onto the shared search form'
---
From the registry's read-only audit of Multitool main 37dca951.
mcpServers:
1. `MCPServerSearch.page` builds `MCPServerPage` by hand from `searcher.search(...)`, with no `list:` and no `filter` (Capabilities/MCP/Registry/MCPServersPages.swift:128-140). Use the one form, `searchPage(query:filter:first:after:list:...)`. Keep one MetadataSearcher and `update(items:)` it; do not make a new one on each call.
2. `total` is nil for the search (MCPServersPages.swift:22-25), but `SearchPage.total` exists since registry d498023. Give `Page.total`.
sessions (`searchSessions`, Capabilities/Sessions/SessionsGraphSearch.swift:256):
3. It has its own codes. `SearchQueryError` becomes `SessionsRefusal(.invalidQuery)` (SessionQueryRequestReader.swift:75). Errors become its own INVALID_CURSOR or SEARCH_FAILED (SessionsToolSearchOperation.swift:207-213). The older parser refuses queries itself (SessionSearchQueryParser.swift:262-413).
4. The order: results are grouped by folder (SessionsGraphSearch.swift:398), and the older port sorts by date with no ranking text (SessionTranscriptSearcher.swift:51-52). `SessionSearchConnection` has no `total` (:395-409). The registry search itself is in ACPAgent.
files: glob and grep are a file walk, not a registry search. That is outside the form, and `total` there fits.
Needs: registry 1acf5ae and Extras 376065e or later. Related: ^6976387 (unified search), ^aqf5fh4.
#search