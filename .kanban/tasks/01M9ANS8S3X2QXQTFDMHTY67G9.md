---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvqz4dpk3y7ytqxz205cx8
  text: 'BLOCKED on FoundationModelsExtras: Extras origin/main has no generic NounAliasTable (or equal API) for a tool with no noun, and no Extras card names this piece. The Extras session must make it first; then ToolInvoker passes it.'
  timestamp: 2026-12-10T11:34:45.133577+00:00
- actor: claude-code
  id: 01m9p85vz4tgn2a3c6e0sktgz7
  text: 'Extras piece is on Extras main be35844: ArgumentAliasTable (table [tool or "*": [canonical arg: [spellings]]]), merged(tool:declared:), canonicalName(of:tool:declared:), rewrite(arguments:tool:declared:) -> arguments + ArgumentAliasReport, conflicting spellings with different values refused CONFLICTING_PARAMETER. Our part: ToolInvoker passes a table with the shared names (file, filePath, dir, cwd ...) for host tools and MCP tools that have no noun table. Waits for the coordinated Extras/Router pin (vbwhfwy) so Multitool pins the same Extras sha as ACPAgent; do it right after that push.'
  timestamp: 2026-12-12T23:07:30.148498+00:00
position_column: todo
position_ordinal: b380
title: One generic alias table for host tools and MCP tools (Extras piece)
---
Lane F (main e801a556) gives the shared argument names only to tools with a noun table (sessions, files, shell, git, MCP servers). Host tools and MCP tools (the tools of a connected MCP server) have no noun table, so the shared names (file, filePath, dir, cwd and the others) do not apply to their arguments.

Piece for Extras: one generic NounAliasTable (or an equal API) that a tool with no noun gives to `OperationResolver.argumentRenames(verb:parameters:declaredAliases:in:)`, so the same rule applies to host and MCP tools. Then ToolInvoker passes it for those tools.

Decided by the coordinator: merge lane F first (B), then this card. #aliases