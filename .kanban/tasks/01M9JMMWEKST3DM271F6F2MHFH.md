---
assignees:
- claude-code
attachments:
- 01M9JPKTPCTPBTQAE8FCZEDB7R-extras-c2d9f075.patch
comments:
- actor: claude-code
  id: 01m9jpm2t1er27wrqhwv02w9z0
  text: |-
    ### implement — stuck
    - evidence: branch card-pinmove head f39e1755. `/tmp/sah-build-remote swift test --force-resolved-versions` after `swift package clean`: 5739 tests in 435 suites passed, 1 known issue (SessionsConformanceTests "read inbox").
    - BLOCKER: no pushed FoundationModelsCodeContext commit (42e6273, nor main 440a830) compiles with Extras c2d9f075. `CodeContextGraph+Group.swift` `schemaOnlyGroup()` calls `SchemaOnlyGraphQLEndpoint` with no `executableSchema:`. It needs `executableSchema: try CodeContextGraphAPI.makeSchema().schema` (and `makeSchema` made non-private).
    - ready: attached extras-c2d9f075.patch (pin, the six Multitool schema-only endpoints, a red-then-green test, and the GroupFingerprint helper). Verified in a scratch copy with CodeContext 42e6273 patched with that one line: 5740 tests, the only failures were the fingerprint exit test (SIGBUS: the helper walked the cyclic GraphQLSchema); after the helper fix the 6 SchemaOnlyGroupTests pass. No full run of the final patch.
    - no Multitool schema-only group has an optional custom-scalar input field (checked the golden SDLs), so no gate test for one.
    - composed endpoint: `GraphQLGate.check` with `GraphQLGateSchema(endpoint: composedEndpoint)` refuses the same document with GATE_CANNOT_CHECK. Not changed (accepted).
    - remote build note: a failed build of the patch left stale objects on the remote Mac and the next link failed with undefined symbols; `swift package clean` through sah-build-remote fixed it.
    - next: get a CodeContext id that passes executableSchema, pin it with Extras c2d9f075, apply the patch, full run.
  timestamp: 2026-12-11T14:02:58.241141+00:00
position_column: done
position_ordinal: ffffffffffe980
title: Pin CodeContext step 5 and Extras 2c23d200, and gate each group with its executable schema
---
Branch `card-pinmove` (worktree `.claude/worktrees/pinmove`, from origin/main 33af7a70).

1. Pin move in Package.resolved: FoundationModelsCodeContext to its step 5 main (42e6273026e9dc1c0abb60b44e4b271eab18e1e5), FoundationModelsExtras to c2d9f075c203922c78cb608a37266e8e04229e5a (replaces 2c23d200, contains it). Fix what breaks. Extras `GraphQLDocumentRefusal` has three new public cases, and Extras refuses repeated operation and fragment names at its door.
2. Gate schemas (a step 5 blocker from ACPAgent): build each group's gate schema from `group.endpoint(nil).executableSchema`, with the SDL-built one when nil. Never weaken a refusal.
3. Extras c2d9f075 is BREAKING: `SchemaOnlyGraphQLEndpoint(name:version:scope:schema:executableSchema:fieldMarks:nameHints:)`. Every Multitool schema-only endpoint passes the schema its resolvers run on, built in Swift.
4. Merge origin/main f70ff92d, then one full run on the final commit.

## Subtasks
- [x] Move the pins to CodeContext 42e6273 and Extras 2c23d200 and build with `--force-resolved-versions`
- [x] Test: each Multitool door answers a refusal for ten identical `query M` operations
- [x] Red test then fix: composed endpoint, mounted field check, mutation that leaves out an optional custom-scalar input
- [x] Test and report `GraphQLGateSchema(endpoint: composedEndpoint)` with the same document
- [x] Merge origin/main f70ff92d
- [ ] BLOCKED: pin Extras c2d9f075 and give each schema-only endpoint its schema (patch attached; needs a CodeContext id)
- [x] Full test run on the committed head