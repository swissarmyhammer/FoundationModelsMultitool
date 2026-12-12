---
assignees:
- claude-code
position_column: done
position_ordinal: fffffffff680
title: 'search mcp servers gives the Trash corrective (nouns: on the searcher)'
---
HELP CARD for the registry session, AFTER ^tkp74wr Part A is merged (coordinator, 2026-12-08). Base it on origin/main 139264c3 or later, with our main pins file.
Why: `search mcp servers` with `trashed` (or `is:trashed`) does not give Extras' `Trash.searchCorrective`. The one searcher in `MCPServerRegistry.searchPage` is built with no `nouns:`.
Work:
- [ ] Give the searcher in MCPServerRegistry its `nouns:` (the mcp server noun table with its Trash), so that a search that asks for trashed servers gets the shared corrective (search the Trash through the list filter `is:trashed`), and not an empty page with no reason.
- [ ] The same corrective on the GraphQL `searchMCPServers` and on the tool's `search mcp servers`.
Files: Capabilities/MCP/Registry/MCPServerRegistry.swift (the searcher), MCPServersPages.swift (the search page), and the mcpServers tests and golden (record them locally).
Acceptance:
- `search mcp servers` with `filter: "is:trashed"` gives the corrective text and code that Extras defines.
- A normal search is unchanged.
- The group check stays at zero known issues.
#mcp #search