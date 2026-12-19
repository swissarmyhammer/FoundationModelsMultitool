---
comments:
- actor: claude-code
  id: 01ma5zrt0rkm9t7wv3bwgzkjz2
  text: |-
    Research (implement):
    - The endpoint has no approver at all: `MCPServersGraph.endpoint(of:)` is a per-registry cached factory, and `MCPServersTool.init(registry:approve:)` builds it with no approver. So the approver has to reach the endpoint: plan is `MCPServersGraph.endpoint(of:approve:)` keeping the stored approver when none is given (default `MCPServersTool.askTheUser`), the tool passing its own.
    - Consequence to flag: `askTheUser` answers false with no `ToolContext`, so a CLIENT call of addMCPServer / an updateMCPServer of command/args/url is refused unless the host gives an approver. FoundationModelsACPAgent builds `MCPServersGraph.endpoint(of:)` for its clients (RoutedACPAgent) and `MCPServersTool(registry:)` with the default approver; its `MCPEditReconnectTests` also calls `MCPServerUpdate(args:)`, which N46 changes to `.set(...)`. Both need lines in ACPAgent (follow-up card).
    - Validate once vs race-safety: `registry.add` re-checks inside its change chain because another writer can add the same name while the user decides. Keeping the approval out of the chain (a dialog must not block every other change) means the shared path validates once before the approval, and the registry's save-time check stays as the registry's own invariant.
    - Refusal codes: the GraphQL side needs a code for a declined approval; `MCPServersRefusal.Kind` is CaseIterable and `GuideNamesTests` requires docs/GUIDE.md to name each code.
  timestamp: 2026-12-19T01:48:24.472160+00:00
- actor: claude-code
  id: 01ma613hqv3m2gy32n1gb4978x
  text: |-
    Implementation landed (not staged, not committed):
    - One path: `MCPServersToolContext.add(_:)` and `edit(named:with:)` (new MCPServersToolContext+Changes.swift). The op and the mutation each resolve their wire shape at the edge (`NAME=value` text via envMap/headerMap; `{name,value}` objects via MCPServersGraphSettingInput.map) and call `MCPServerEntry.requested(name:command:args:env:url:headers:enabled:tags:)`, the one transport rule (stdio+headers and http+args/env are `conflictingTransport` → INVALID_MCP_SERVER on GraphQL, the same text on the op). `MCPServersToolText.entry` is gone; `MCPServersGraphAddInput.entry()` calls the shared builder.
    - Validate once: `registry.validate` is gone. New internal `MCPServerRegistry.add(_:after:)` checks the rules once and the name before the approval, runs the approval OUT of the change chain, and the save re-checks only the name against the list as it is then (another writer may add the name while the user decides). Public `add(_:)` checks the rules outside the chain, then the name inside. `refuseTakenName(of:in:)` is shared with the rename check.
    - Approval on GraphQL: `MCPServersGraph.endpoint(of:approve:)` sets the approver of the cached endpoint (`endpoint(of:)` keeps it; first value `MCPServersTool.askTheUser`); `MCPServersTool.init` passes its approver. `MCPServersGraphContext.changes` is an `MCPServersToolContext` (registry + approver). A decline is `MCPServersRefusal.declined`, code `MCP_SERVER_CHANGE_DECLINED`, thrown by `requireApproval` for both doors (the op's text now starts with the code, like MCP_SERVERS_UNAVAILABLE). Schema descriptions of addMCPServer/updateMCPServer and the golden say so; docs/GUIDE.md names the code and the path.
    - N46: `FieldChange<Value> { keep; set(Value) }` (public, with `init(_ given: Value?)`, `resolved(keeping:)`, `map`, `isSet`). `MCPServerUpdate` fields are `FieldChange`; `addTags`/`removeTags` are `[String]` defaulting to `[]`. Edges resolve with `FieldChange(optional)`.
    - Existing GraphQL test fixtures that build `endpoint(of:)` with no tool now pass `{ _ in true }` (MCPServersGraphTests, MCPServerHostRefusalTests, PersonNoticeTests, MCPServersAliasTests); `MCPServersToolTests.Setup` is internal so the new suite reuses it.
    - TDD: MCPServersGraphApprovalTests watched RED (11 failing cases: no question asked, no decline code, stdio+headers accepted) then GREEN. The parity test (op and mutation store the same server) and the rename/rule-refusal no-question tests passed before the change: they guard behavior that already held. FieldChangeTests: the first four were RED as a compile failure; the two `map` tests were written before `map` but not run RED separately.
    - Follow-up filed: ^r49q57r (ACPAgent: approver for its clients, `MCPServerUpdate(args: .set(...))` in its tests).
  timestamp: 2026-12-19T02:11:45.019991+00:00
- actor: claude-code
  id: 01ma613mqg95d2pr0cmtqfr4m6
  text: |-
    ### implement — changed
    - evidence: `swift test` 5355 tests in 416 suites passed, 0 failures, no compiler warnings (only the SwiftPM build-system note "missing creator for mutated node" for the mlx bundle). 21 files: Sources/.../MCP/Registry/{FieldChange.swift (new), MCPServersToolContext+Changes.swift (new), MCPServerRegistry.swift, MCPServersGraph.swift, MCPServersGraphSchema.swift, MCPServersGraphTypes.swift, MCPServersTool.swift, MCPServersToolOperations.swift}; Tests/.../{FieldChangeTests.swift (new), MCPServersGraphApprovalTests.swift (new), Goldens/mcpServers.graphql, MCPServerEditReconnectTests.swift, MCPServerHostRefusalTests.swift, MCPServerRegistryTests.swift, MCPServersAliasTests.swift, MCPServersGraphTests.swift, MCPServersToolTests.swift, PersonNoticeTests.swift}; docs/GUIDE.md
    - next: /review
  timestamp: 2026-12-19T02:11:48.080918+00:00
- actor: claude-code
  id: 01ma613rrtb8qe2z2h0vcssttm
  text: 'Correction to the step record above: the file count is 19 (8 sources, 10 tests, 1 doc), not 21. The list itself is right.'
  timestamp: 2026-12-19T02:11:52.218708+00:00
- actor: claude-code
  id: 01ma61d7xjqn6adcy36zacwbfh
  text: |-
    Coordinator change applied: a client's own change is not asked or declined.
    - `MCPServerChangeCaller { agent; person }` (MCPServersToolContext+Changes.swift), with `init(viewer:)`: no viewer → agent, a viewer → person — the rule of the person notices. The shared `add(_:by:)` and `edit(named:with:by:)` ask the approver only for `.agent`; `.person` goes straight to `registry.add` / `registry.edit`. The op passes `.agent`; the mutations pass `MCPServersGraphContext.caller` (derived from the viewer).
    - Tests (RED first, 9 issues, then GREEN): a client add with a declining approver is applied and asks nothing; a client update of command/args/url asks nothing; the existing no-viewer tests keep the agent asking and declining.
    - Schema descriptions, golden and docs/GUIDE.md say an agent's change is approved and a client's is the user's own. The `{ _ in true }` approver in MCPServerHostRefusalTests (client viewer) is no longer needed and is reverted.
    - ^r49q57r trimmed to the `MCPServerUpdate(args: .set(...))` line for ACPAgent; the client-approver part is gone.
  timestamp: 2026-12-19T02:17:02.642064+00:00
- actor: claude-code
  id: 01ma61daekq8289q4fzh09kkny
  text: |-
    ### implement — changed
    - evidence: `swift test` 5358 tests in 416 suites passed, 0 failures, no compiler warnings. 18 files: Sources/.../MCP/Registry/{FieldChange.swift (new), MCPServersToolContext+Changes.swift (new), MCPServerRegistry.swift, MCPServersGraph.swift, MCPServersGraphSchema.swift, MCPServersGraphTypes.swift, MCPServersTool.swift, MCPServersToolOperations.swift}; Tests/.../{FieldChangeTests.swift (new), MCPServersGraphApprovalTests.swift (new), Goldens/mcpServers.graphql, MCPServerEditReconnectTests.swift, MCPServerRegistryTests.swift, MCPServersAliasTests.swift, MCPServersGraphTests.swift, MCPServersToolTests.swift, PersonNoticeTests.swift}; docs/GUIDE.md
    - next: /review
  timestamp: 2026-12-19T02:17:05.235521+00:00
- actor: claude-code
  id: 01ma61fnt1dv6r2xc0k6ed2e2v
  text: |-
    ### test — green
    - evidence: swift test — Test run with 5358 tests in 416 suites passed, 0 failed, 0 skipped; only warning is the pre-existing mlx-swift_Cmlx.bundle "missing creator" message
    - next: review
  timestamp: 2026-12-19T02:18:22.401894+00:00
depends_on: []
position_column: doing
position_ordinal: '80'
title: 'MCP server add/edit: one path with the same approval (D4 + N46)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

Default: GraphQL asks the same approval as the op.

## Items (from ^4zxajyy, verbatim)

- [x] **D4. MCP server add and update are written twice, and the GraphQL side skips the user approval.**
  - Op: `add mcp server` (MCP/Registry/MCPServersToolOperations.swift:325-339) runs `MCPServersToolText.entry` (1011-1023) + `envMap`/`headerMap` (1030-1060) → `registry.validate` → `requireApproval` → `registry.add`. `edit mcp server` (398-417) runs `registry.changed` → `requireApproval` when `changesWhatRuns` → `registry.edit`.
  - GraphQL: `addMCPServer` (MCPServersGraph.swift:350-361) runs `MCPServersGraphAddInput.entry()` (MCPServersGraphTypes.swift:332-349) → `registry.add`. `updateMCPServer` (:371-381) runs `registry.update`.
  - Differences:
    - GraphQL asks the user for no approval for an add, or for a change of command, args or url, and the agent can reach that endpoint.
    - The op refuses a stdio server with headers; GraphQL drops the headers without a word.
    - The op reads `NAME=value` text; GraphQL reads `{name, value}` objects.
    - The op validates twice: `validate`, then `add` validates again.
  - Fix: One function on `MCPServersToolContext` (or a shared registry-side context) takes a neutral entry shape. It builds the entry, validates once, asks for the approval and makes the registry call. Both resolvers call it. The GraphQL caller's approval policy (the agent through GraphQL must be approved; a client may be pre-approved) is for the user to decide.
- [x] **N46.** `MCPServerUpdate` (MCPServerRegistry.swift:36-64; use :455).
  - `nil` means keep the field.
  - Enum: `FieldChange<T> { case keep; case set(T) }`.
  - Resolve in the op and mutation inputs. This goes with D4.