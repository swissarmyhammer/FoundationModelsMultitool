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
- actor: claude-code
  id: 01m9pajzepf04cjee01rvdhb5g
  text: 'Lane alias-table: worktree FMM-alias-table, branch lane/alias-table. Extras pinned be35844839c7b1c25e8d5c228bcf6292c3c8e20c (Package.resolved). Design: SharedArgumentNames.table (static, from FileNames.pathAliases/patternAliases and ShellNames.workingDirectoryAliases) under "*"; ArgumentSpellings.of uses table.merged(tool:declared:) for tools with no noun table, keeping only the declared parameters (a name the schema does not have is never given to the tool; this also resolves dir as path vs workingDirectory by what the tool declares); conflicts go through the existing ParameterReader path (ToolInvokerError .conflictingParameter, code CONFLICTING_PARAMETER via ToolInvokerRefusal); repeated aliases the call used are notes in invokeNoting. Full run on final head pending.'
  timestamp: 2026-12-12T23:49:36.854012+00:00
position_column: done
position_ordinal: ffffffffffffa780
title: One generic alias table for host tools and MCP tools (Extras piece)
---
Lane F (main e801a556) gives the shared argument names only to tools with a noun table (sessions, files, shell, git, MCP servers). Host tools and MCP tools (the tools of a connected MCP server) have no noun table, so the shared names (file, filePath, dir, cwd and the others) do not apply to their arguments.

Extras piece is DONE: main be35844, `ArgumentAliasTable` (Sources/Operations; table [tool name or "*": [canonical arg: [spellings]]]; `merged(tool:declared:)`, `canonicalName(of:tool:declared:)`, static `canonicalName(of:among:)`, `repeatedAliases`, `rewrite(arguments:tool:declared:)` returns arguments + `ArgumentAliasReport`; conflicting spellings with different values refused CONFLICTING_PARAMETER; unknown arguments pass through; docs/GUIDE.md section).

Our part: ToolInvoker passes a table holding the shared names (file, filePath, dir, cwd ...) for host tools and MCP tools that have no noun table, so the same rule applies. Pin Extras be35844 (Router names Extras by branch main, so one graph holds). #aliases