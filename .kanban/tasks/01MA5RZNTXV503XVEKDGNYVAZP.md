---
depends_on:
- 01MA5RZMJ9M939F01FYXMFDE73
position_column: todo
position_ordinal: '8580'
title: 'MCP server add/edit: one path with the same approval (D4 + N46)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

Default: GraphQL asks the same approval as the op.

## Items (from ^4zxajyy, verbatim)

- [ ] **D4. MCP server add and update are written twice, and the GraphQL side skips the user approval.**
  - Op: `add mcp server` (MCP/Registry/MCPServersToolOperations.swift:325-339) runs `MCPServersToolText.entry` (1011-1023) + `envMap`/`headerMap` (1030-1060) → `registry.validate` → `requireApproval` → `registry.add`. `edit mcp server` (398-417) runs `registry.changed` → `requireApproval` when `changesWhatRuns` → `registry.edit`.
  - GraphQL: `addMCPServer` (MCPServersGraph.swift:350-361) runs `MCPServersGraphAddInput.entry()` (MCPServersGraphTypes.swift:332-349) → `registry.add`. `updateMCPServer` (:371-381) runs `registry.update`.
  - Differences:
    - GraphQL asks the user for no approval for an add, or for a change of command, args or url, and the agent can reach that endpoint.
    - The op refuses a stdio server with headers; GraphQL drops the headers without a word.
    - The op reads `NAME=value` text; GraphQL reads `{name, value}` objects.
    - The op validates twice: `validate`, then `add` validates again.
  - Fix: One function on `MCPServersToolContext` (or a shared registry-side context) takes a neutral entry shape. It builds the entry, validates once, asks for the approval and makes the registry call. Both resolvers call it. The GraphQL caller's approval policy (the agent through GraphQL must be approved; a client may be pre-approved) is for the user to decide.
- [ ] **N46.** `MCPServerUpdate` (MCPServerRegistry.swift:36-64; use :455).
  - `nil` means keep the field.
  - Enum: `FieldChange<T> { case keep; case set(T) }`.
  - Resolve in the op and mutation inputs. This goes with D4.