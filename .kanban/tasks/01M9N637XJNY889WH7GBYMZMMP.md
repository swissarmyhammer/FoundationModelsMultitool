---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n779my0pfkmf9xjmn4dn3q
  text: 'STUCK (2026-12-12). Lane lane-7bgcnjr, commits f7909bd4 (Sources: gate, marks, content reads, secret mechanisms, caller trust removed; src builds green on old Extras c2d9f075) and a WIP tests commit. BLOCKER for the pin to Extras c503d03: FoundationModelsCodeContext origin/main (845c76f) and FoundationModelsRouter (2 files) still use removed Extras names (GraphQLFieldMarks, GraphQLGateSchema, GraphQLFieldCheck, GraphQLFieldDenial, OperationFact `facts:` on @Operation), so `swift build` against c503d03 fails inside CodeContext before Multitool compiles; Multitool cannot be verified until those two packages move to c503d03. Also decided/needed: GroupFolderCheck returns GraphQLFieldDenial (removed in Extras) so it must be redesigned or removed (viewer-trust folder hook). Remaining after that: tests rewrite (ComposedGraphQLPrePassTests helpers used by ~8 suites, test endpoints with GraphQLFieldMark), docs/SECURITY.md, docs/GUIDE.md, goldens, IntegrationTests build, crash-guard removal via GraphQLDocumentDoor.admit, full run.'
  timestamp: 2026-12-12T13:31:33.918779+00:00
position_column: done
position_ordinal: ffffffffffff8d80
title: '7bgcnjr A: the gate and the secret mechanisms'
---
Part A of ^7bgcnjr: remove the per-field gate, trust/caller refusals, content-read questions, the secret-value mechanisms, the gate-motivated document limits; reduce InnerCallCheck/SandboxGlobalGate to a plain hand-off. Lane worktree .claude/worktrees/lane-7bgcnjr. Not in scope: PathGuard/readOnly/allowSymlinks/session export/SOURCE_NOT_CALLER/SessionAccessSource (other lane), Web guard (other lane). #break #security-removal