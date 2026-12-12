---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bnjkdkyymc52k5hksaeb0p
  text: |-
    HELP CARD, which also takes the mcpServers half of ^tkp74wr (items 1-2). START it only after the op-descriptor lane (branch op-descriptor-pin) is on main, because it needs registry 1acf5ae and the new Extras pins. Branch `help/01M9BACM`.
    Files: Capabilities/MCP/Registry/MCPServersPages.swift, MCPServersGraph.swift (the search field only), the `search` op of MCPServersTool's operations file, and the mcpServers tests and golden (record locally).
    Acceptance:
    - `searchMCPServers(query, filter, first, after)` goes through the registry's `searchPage(query:filter:first:after:list:)`.
    - There is ONE MetadataSearcher, kept and `update(items:)`-ed.
    - `total` is `Page.total`, not nil, and `rows` come from `SearchHit.row(noun:)`.
    - The tool's `search` op takes the same `filter`.
    - The group-check known issue "has no argument filter" is removed.
  timestamp: 2026-12-08T20:30:00.115204+00:00
position_column: done
position_ordinal: ffffffffe880
title: searchMCPServers takes the standard filter argument
---
From step 3a (01M9B5X1D5DZMNG7END1EZ7EQN, 2026-12-08): the group check of `mcpServers` says "The field search of the group mcpServers (Query.searchMCPServers) has no argument filter." It is a named known issue until this card is done.
- [ ] `searchMCPServers(query:, filter:, first:, after:)`: the `filter` in the one query syntax, through the registry (`searchPage` when it is pinned, or `SearchQuery.matches`), and the same `filter` in the tool's `search mcp servers` op, for the old check.
- [ ] Remove the known issue. Tests. #unified-namespace #mcp