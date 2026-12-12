---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffff8d80
title: updateMCPServer marks depend on the input (tag-only is change only)
---
Coordinator decision (b), 2026-12-09, for us and for Marketplaces' updateMarketplace: the mark of a field that serves several operations depends on its INPUT. Extras owns the mark API (`GraphQLFieldMark.selections: [GraphQLInputSelection]`, proposed, with a `selections:` parameter on `derivedFieldMarks`); Rules owns the field check.
- [ ] Pin the Extras commit that has it (Extras sends the id).
- [ ] mcpServers marks: tag-only → `tag mcp server` (change), untag-only → untag (change), `enabled: true` → enable (change, network), `enabled: false` → disable. Every other input fails closed to the union.
- [ ] Gate tests: a tag-only update carries `change` only (0 judge calls); a url update carries the union.
- [ ] Remove the named known issue "a tag or rename of an MCP server is 1 judge call".
Until then: a tag of an MCP server costs one judge call, as a named known issue.
#mcp #gate