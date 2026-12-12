---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9as67esns426afvm5m4yjst
  text: |-
    STEP 2 RELEASED by the coordinator (2026-12-08). The design is accepted: Extras main 035050d, docs/SHARED-SURFACES.md "The unified namespace".
    - Build M1–M8 BESIDE what exists. Remove nothing of today's surface in step 2. The removal of `makeStandaloneTools` and of the old endpoint tools is step 5, with the host, released later.
    - Answers: Q1 the endpoint name is `sah`. Q7 option B: `searchTools` indexes the model view, the MCP server tools and the app tools, NOT the groups. Q8 the plain capability tools become noun tools in the `@Operation` form. Q10 the version is the sorted list of the group versions. Git and environment are new groups with no tool.
    - Use the priority entry `/tmp/sah-build-first` for the composer lane (M3) only.
    - Each lane takes the Extras step-1 pieces by id as they land. At 035050d none is on Extras main yet.
    - Send the coordinator the id of each lane at its merge.
  timestamp: 2026-12-08T12:13:54.521993+00:00
- actor: wballard
  id: 01m9fvj9gmcr0v035xcgbhahc9
  text: 'STALE: overtaken by the step lanes. M1 to M5 are on main (f8080da1, 5d19f27f, f21d2875, 705d76c0, 214c0e93); the M6 noun tools are on main (files, shell, web, snapshots); the removal of the old surface (M7) is step 5 on branch step5-old-surface; M8 is card y2z0j2t.'
  timestamp: 2026-12-10T11:31:39.156787+00:00
position_column: done
position_ordinal: ffffffffffa980
title: The tool surface of 2026-12-08
---
USER DECISION (2026-12-08), from TestudoApp `features/catalog-contract.md` on main 1e06c3fd, section "How a tool is offered to a model". Design: Extras `docs/SHARED-SURFACES.md` "The unified namespace", and our half at /tmp/sah-shared/multitool-unified-graphql-half.md. HOLD: change no surface code until the coordinator releases each step.

## The rule
- Each operation declares its exposure: GraphQL, tool or both. There is no default.
- ONE mount makes a tool operation three things: a direct tool call, a `runCode` function and a `searchTools` entry.
- A direct tool is ONE tool for each noun, with the verb as `op`.
- `searchTools` and `runCode` are direct only.
- `graphql` runs a document on the ONE unified endpoint, with introspection and a generated map.
- MCP server tools and app tools are found with search and called through `runCode`.
- A model searches; the app lists and shows.
- Verb families: start = run = use; read = fetch = open.

## Our operations and their marks
TOOL (both: a direct noun-tool `op`, a snippet function, a search entry, and the GraphQL group where one exists), 17:
- sessions: search sessions, read session, send message, reply message, read inbox
- files: search files (today glob and grep), read file, write file, edit file, list files, trash file (today delete)
- shell: run shell (today execute; aliases start, use), read shell (today getLines), search shell (today grepHistory)
- web: search web, read web (today fetch; aliases fetch, open)
- snapshots: take snapshot

DOORS (direct only): searchTools, runCode. NEW door: graphql (direct, and `tools.graphql`).

GRAPHQL ONLY (no tool operation):
- sessions: list, show, add, edit/update, trash (today remove), restore (putBack), emptyTrash, tag, untag, fork, export, shares (add, show, edit, remove); edit message (held branch)
- external sessions: list, read, count, continue, rebuild index
- mcpServers, all 11: list, show, search, add, edit, remove, enable, disable, tag, untag, list diagnostics
- files: patch, make folder, remove folder (inferred from the user's list)
- snapshots: list, rollback
- git, all 8 (status, diff, log, show, blame, branches, changes, commit): a GRAPH in GraphQL. NEW work: a git group.
- environment, all 3 (now, os, variables): a small group. NEW work: an environment group.
- MCP server tools and app tools: FOUND only (search, then runCode).

## The work it means for Multitool (lanes; each waits for its release)
- [ ] M1: `OperationDescriptor.exposure` is read in `RegistrySource.verbs(of:)`. The model view gives the verbs, `tools.*` and the index. A refusal when an operation has no mark.
- [ ] M2: `Capability.graphQLGroups`, `Registry.graphQLGroups`, and the `.duplicateGroup` refusal.
- [ ] M3: the composer. The schema merge with the `typeClash` refusal; delegation, one package document for each group selection; error re-pathing; `<group>Changed` feeds; the per-group scope, with `UNKNOWN_GROUP` and `SESSION_REQUIRED`; the gate pre-pass with `groupPath` and `parentOnly`.
- [ ] M4: `ComposedGraphQLEndpoint` and its version.
- [ ] M5: the `graphql` tool, `tools.graphql`, introspection, and the generated map (`mapLine` of each group).
- [ ] M6: `makeSessionToolsAndStaging` returns the 3 doors plus one direct tool for each noun with a generated description and `op` choices. The files, shell, web and snapshots capability tools become `@Operation` noun tools with marks. sessions and mcpServers get their marks. New groups: git and environment. Rename the snapshots `FileChange` to `SnapshotFileChange`.
- [ ] M7: MCP server tools are found only (registry and index, no direct tool). Remove `MultiTool: GraphQLEndpointTool` after ACPAgent A2.
- [ ] M8: after Router ^a3vfntc, call `replaceTools` once at each registry change (card 01M9ARXE9X2HSEXGKJGY2Z0J2T).
- [ ] Each break goes to ACPAgent and TestudoApp with its old and new line, before its push. #tool-consistency