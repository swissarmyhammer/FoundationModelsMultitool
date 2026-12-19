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
- actor: claude-code
  id: 01ma61r8vc4srs5j1ft3ahe0vs
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD (ed4d5c1d): engine 1 finding (confirmed 1, refuted 0) — MCPServersToolOperations.swift:536 duplication/duplication. Requested checks: 2 findings — MCPServerRegistry.swift:100 (env/headers edits skip approval), MCPServersToolContext+Changes.swift:70 (edit approval race: saved entry not compared to approved preview). Passed: one entry builder (MCPServerEntry.requested is the only MCPServerEntry construction in Sources; registry.validate removed; one check(_:)); MCPServerUpdate has no optional fields (FieldChange<T> + non-optional addTags/removeTags); add approval runs outside the queue and addNow re-checks the name.
    - next: /implement ^gnyvazp to resolve the 3 open items; task stays in review.
  timestamp: 2026-12-19T02:23:04.044635+00:00
- actor: claude-code
  id: 01ma61rrsmbpcsjey0kfrt0wbf
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — one add/edit path, approval for agent callers, FieldChange
    - test: green — swift test 5358
    - commit: ed4d5c1d (local)
    - review: findings — MCPServersToolOperations.swift:536, MCPServerRegistry.swift:100, MCPServersToolContext+Changes.swift:70
  timestamp: 2026-12-19T02:23:20.372321+00:00
- actor: claude-code
  id: 01ma61vzjn2q9cefm5ag5k9nq0
  text: |-
    Research for the 3 review findings (implement pass 2):
    - Duplication sweep of MCPServersToolOperations.swift: besides EnableMCPServer/DisableMCPServer.execute, TagMCPServer/UntagMCPServer.execute (call, noteChange(.changed), tags(of:)) and MCPServersToolText.headerMap/envMap (same parse, differ only in the refusal text) are near-copies. Plan: one setEnabled helper (verb + notice kind derived from the Bool), one retag helper taking the MCPServerUpdate, one pair-map parser taking the refusal text. registry.setEnabled stays untouched.
    - Approval scope: `changesWhatRuns` (public, only caller MCPServersToolContext.edit; no use in other packages) becomes the transport rule `command/args/env/url/headers isSet`, sharing the stdio/http key sets that `applied(to:)` already computes. `what(_:)` gains the env NAME=value list and header NAME=keychain:<item> list (stored values; header values are always keychain references because check(_:) refuses literals; nothing is resolved).
    - Race: plan is `MCPServerRegistry.edit(named:with:after:)`, mirroring `add(_:after:)`: preview + rules outside the chain, approval outside the chain, then in the chain the save refuses unless the stored server named `name` still equals the one the preview was built from. New `MCPServerRegistryError.changedWhileDeciding(String)` → new `MCPServersRefusal.Kind` code on GraphQL (GUIDE.md table must name it: GuideNamesTests). `registry.changed(named:with:)` loses its only caller and goes.
  timestamp: 2026-12-19T02:25:05.621364+00:00
- actor: claude-code
  id: 01ma62j0nzfmzcjn4fk5g36ekb
  text: |-
    Review findings resolved (not staged, not committed):
    1. duplication (MCPServersToolOperations.swift): one `MCPServersToolContext.change(named:with:reply:)` does update → noteChange(update.noticeKind) → reply; `setEnabled(_:named:)` (verb and notice kind derived from the Bool) is the one body of enable/disable, and tag/untag call `change` with `MCPServerUpdate(addTags:/removeTags:)`. Same sweep: `headerMap`/`envMap` forward to one `map(_:refusal:)` parser; `names(_:_:)` and the new `settings(_:_:)` share one `listed(_:after:as:)`. registry.setEnabled/tag/untag untouched. Behavior guarded by the existing enable/disable/tag tests plus a new header-refusal test (`editWithABadHeader`; it passed before the refactor — a guard, not a RED).
    2. approval scope: `MCPServerUpdate.changesWhatRuns` → `changesTransport` = `givesStdioKeys || givesHTTPKeys` (command/args/env, url/headers), the same key sets `applied(to:)` now reads. One rule, used by `MCPServersToolContext.edit` for both routes. `what(_:)` appends ` with the env NAME=value, …` / ` with the headers NAME=keychain:<item>, …` (stored values, sorted by name; nothing resolved). Descriptions (tool, edit op, updateMCPServer schema + golden, GUIDE.md) name env and headers. RED first: op env-only/headers-only edits asked nothing and saved on decline; GraphQL env/headers update cases likewise; add questions lacked env/headers.
    3. race: new `MCPServerRegistry.edit(named:with:after:)` mirrors `add(_:after:)`: preview + rules outside the chain, approval outside, then in the chain the save refuses with new `MCPServerRegistryError.changedWhileDeciding(name)` unless the stored server named `name` still equals the one the preview was built from (removed counts as changed). Shared save body `save(_:at:of:)` serves both edit entry points; `registry.changed(named:with:)` lost its only caller and is deleted. GraphQL code `MCP_SERVER_CHANGED` (new `MCPServersRefusal.Kind.changed`), the op answers the same description text; GUIDE.md table names it; MCPServerFinding lists the case. RED was the compile failure of the missing `after:` entry point; tests: a write during the approval → refused and the other write stays; no write → the approved server is stored; GraphQL → MCP_SERVER_CHANGED.
    - Checked: ACPAgent only uses `MCPServerRegistryError.reservedName` in a test (no exhaustive switch), and nothing outside this package used `changesWhatRuns`.
  timestamp: 2026-12-19T02:37:07.647419+00:00
- actor: claude-code
  id: 01ma62j3hqgr76msy25sgv83h2
  text: |-
    ### implement — changed
    - evidence: `swift test` 5367 tests in 416 suites passed, 0 failures, no compiler warnings (only the SwiftPM "missing creator" note for the mlx bundle). 3/3 review findings ticked. 14 files: Sources/.../MCP/Registry/{MCPServerFinding.swift, MCPServerRegistry.swift, MCPServerRegistryError.swift, MCPServersGraph.swift, MCPServersGraphSchema.swift, MCPServersGraphTypes.swift, MCPServersTool.swift, MCPServersToolContext+Changes.swift, MCPServersToolOperations.swift}; Tests/.../{Goldens/mcpServers.graphql, MCPServerRegistryTests.swift, MCPServersGraphApprovalTests.swift, MCPServersToolTests.swift}; docs/GUIDE.md
    - next: /review
  timestamp: 2026-12-19T02:37:10.583910+00:00
- actor: claude-code
  id: 01ma62nq659h8k4n4m042735cz
  text: |-
    ### test — green
    - evidence: swift test — 5367 tests in 416 suites passed, 0 failed, 0 skipped; only warning is the pre-existing mlx-swift_Cmlx.bundle "missing creator" message
    - next: review
  timestamp: 2026-12-19T02:39:08.997067+00:00
- actor: claude-code
  id: 01ma62w1b5vvz3wqf8xh4f244d
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (6a2294a2) — 0 findings, 0 confirmed, 1 refuted, 21 attempted; 12 files reviewed. All prior items checked.
    - prior findings verified: (1) duplication — Enable/Disable/Tag/Untag go through MCPServersToolContext.change(named:with:reply:) / setEnabled(_:named:); the notice kind comes from MCPServerUpdate.noticeKind. (2) approval-scope — changesTransport = command|args|env|url|headers; what(_:) lists env NAME=value and header NAME=keychain:<item>. (3) approval-race — MCPServerRegistry.edit(named:with:after:) checks in the queue that the stored entry equals the one the preview was built from (current[index] == stored), and refuses with changedWhileDeciding / MCP_SERVER_CHANGED otherwise.
    - secret check: the approval text uses the stored values only; it does not read the Keychain. Headers must be keychain:<item> (literalSecret refuses others). Env values are shown as stored. They go to the person through an elicitation (askTheUser), not into the model's tool result. Model-facing results still list env/header names only. A literal value in env is the person's or the agent's own text, and the person sees it in the approval.
    - next: none
  timestamp: 2026-12-19T02:42:36.005099+00:00
- actor: claude-code
  id: 01ma62wgwk4av23cr8ck38xrmn
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — env/headers ask; compare-and-set edit (MCP_SERVER_CHANGED); one change helper
    - test: green — swift test 5367
    - commit: 6a2294a2 (pushed with ed4d5c1d)
    - review: clean — 0 findings
    - open for the user: env values can hold a plain-text secret, shown to the person (never the model) in the approval prompt; requiring keychain refs for env like headers is a policy choice
  timestamp: 2026-12-19T02:42:51.923511+00:00
depends_on: []
position_column: done
position_ordinal: ffffffffffffc980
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

## Review Findings (2026-12-18 20:18)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified. 16 file(s) reviewed, 6 not reviewed.

> 4 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 4 file(s)

> 2 file(s) not reviewed — no validator matched:
> - `Tests/FoundationModelsMultitoolTests/Goldens/mcpServers.graphql` — no validator matches this file
> - `docs/GUIDE.md` — no validator matches this file

- [x] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolOperations.swift:536` `duplication/duplication` — EnableMCPServer.execute and DisableMCPServer.execute are near-verbatim copies. Each calls context.registry.update(named: id, with: MCPServerUpdate(enabled: .set(...))), then noteChange, then returns a 'Turned on/off MCP server' line plus applies(enabled:). They differ only by the Bool literal and the turnedOn/turnedOff notice kind. The change edited the update line in both copies, so the two can drift apart. This is one function with an enabled-value argument. Extract one shared helper, for example setEnabled(_ on: Bool, named: id, in context:), that performs the update, noteChange, and reply. Pass the notice kind and the verb text as parameters, or derive them from on. Make EnableMCPServer and DisableMCPServer each call it with their value. Do not change the registry's setEnabled path while doing so.

### Requested checks (orchestrator brief, same pass)

- [x] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServerRegistry.swift:100` `check/approval-scope` — `changesWhatRuns` is `command.isSet || args.isSet || url.isSet`. An agent edit that sets only `env` or only `headers` gets no approval on either route (`edit mcp server` and `updateMCPServer` with no viewer both go through `MCPServersToolContext.edit`). A stdio env change alters what the program runs (for example `NODE_OPTIONS=--require …`, `DYLD_INSERT_LIBRARIES`, `PATH`). An http headers change swaps which `keychain:<item>` secret is sent to the approved url. Include `env.isSet` and `headers.isSet` in the rule. Also make the approval text (`MCPServersToolText.approval(adding:)` / `approval(changing:to:)` via `what(_:)`) show the env names and values and the header names and keychain items, so the user sees what they approve on an add and on an edit. Add tests for both routes.
- [x] `Sources/FoundationModelsMultitool/Capabilities/MCP/Registry/MCPServersToolContext+Changes.swift:70` `check/approval-race` — The edit path builds the preview with `registry.changed(named:with:)`, asks for approval outside the change queue, and then calls `registry.edit(named:with:)`. That call applies the update again to whatever is stored under `name` when it saves. Nothing checks that the saved entry is the approved preview. If another writer changes the server (env, headers, name or enabled, or deletes it and then adds or renames another server to `name`) while the approval is open, the saved server differs from what the user approved. This race goes beyond the re-checked name; `add(_:after:)` closes it for add, but no edit-side guard does. Give the registry an edit-after-approval entry point that mirrors `add(_:after:)`. In the queue, it must check that the stored entry is still the one the preview was built from, or that the re-applied result equals the approved entry, and refuse otherwise. Add a test with a concurrent change during the approval.