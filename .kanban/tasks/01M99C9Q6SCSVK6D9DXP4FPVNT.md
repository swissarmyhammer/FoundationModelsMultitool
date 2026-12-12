---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99swvyt27nh4k09qv19tvqa
  text: |-
    ### done (2026-12-07)
    - main ad73f932a20a90cae526940de5c753ba7cac2024 (lane H: c667e4e2, 48d39137, b0f2c225, merges). Full run 4172 green, 4 known issues.
    - `list mcp servers` and `Query.mcpServers` take `filter` through the registry's `SearchQuery.listPage` (registry cd15bb2 = 1d610fb): the filter is a part of the list identity (a cursor of another filter gives INVALID_CURSOR); a bad filter gives SearchQueryError INVALID_QUERY; a limit below 1 gives INVALID_PAGE_SIZE (was INVALID_MCP_SERVER), also on search; the next-page line of the tool names the filter. Our own page code and MCPServersPageError are gone; one text for the filter argument.
    - Review by hand: merge, 8 MINOR, all corrected in b0f2c225. No finding is open.
    - The sessions tool part waits on branch catalog-list-filters-sessions (de2063f2) for the registry's `SessionSummary: SearchableMetadata` (card 01M974KAJK61GNCH94T5AQ3YH1). The files part is lane E (card 01M98QZ8DYPXPNPG8R693TYABS).
  timestamp: 2026-12-08T03:07:01.978936+00:00
position_column: done
position_ordinal: ffffffffd280
title: The mcpServers list takes the shared filter
---
Lane E (the pages), from the coordinator (2026-12-07), Extras main feebbb0/11a0953 `docs/SHARED-SURFACES.md`: EACH catalog `list` takes `filter: String` in the one query syntax, tested by `SearchQuery.matches`. The `mcpServers` list (tool `list mcp servers` and `Query.mcpServers`) takes no filter today, and the shared conformance will name a list without it.

- [x] `filter` on the tool op and on the field, read with the shared query syntax (no parser of our own), with the pages of `ListPaging` and the list identity of Extras 0931d31 (the filter is a part of the `PageList`).
- [x] Tests: a filter that matches, one that matches none, an invalid filter gives the coded error of Extras, and a cursor of another filter gives INVALID_CURSOR.
- [x] The skill and the guide. #mcp #tool-consistency