---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvqv5cbhdwdjm8xq2vkwxf
  text: 'STALE: overtaken by the snapshots group and noun tool on main: Mutation.takeSnapshot and rollbackSnapshot, take snapshot with exposure .both, rollback snapshot .graphQL; the old verbs go with step 5.'
  timestamp: 2026-12-10T11:34:41.068573+00:00
position_column: done
position_ordinal: ffffffffffaf80
title: 'The snapshots verbs and the snapshots endpoint: take snapshot has no field, and the differences'
---
## Why
- Order of the user (2026-12-07), "All verbs, also work": each operation of a tool has a query or a mutation in the GraphQL endpoint of the same package. It has the same parameter names, the same aliases and the same result. A verb that runs work is a mutation, and the endpoint refuses a viewer with the trust `external` for it. Contract: TestudoApp origin/main f06aadeb, `features/catalog-contract.md`, rule 5 and the paragraph after the first one.
- Source: the audit of 2026-12-07 on Multitool 80cbc5be. Each row below is verified on origin/main 4dca9278. Paths are below `Sources/FoundationModelsMultitool/Capabilities/Snapshots/`.
- For each difference, the card names the two sides. The main session decides which side changes, unless the contract decides it.

## Missing
- `take snapshot`. Tool: `TakeSnapshot.swift:16`, `:67`, with `label`. The endpoint has no mutation that takes a checkpoint. A mutation is necessary. It refuses `external`.

## Different
- `list snapshots`. Tool: `ListSnapshots.swift:18`, `:74`, no parameter (its own session). Endpoint: `Query.checkpoints(sessionId:)` (`SnapshotsGraphSchema.swift:370`).
  - `sessionId` is only in the endpoint, and no stated exception names it (contract rule 4). The main session decides.
  - The tool item has `date` (`SnapshotCheckpoint.swift:37`); the field item has `at` (`SnapshotsGraphSchema.swift:349`). The field item also has `id`, `toolCallId` and `changes`. The main session decides.
  - No page on either side: on the endpoint pages card and on 01M988B2M8R3ZCWRV2Z9W21DQJ.
- `rollback snapshot`. Tool: `RollbackSnapshot.swift:25`, `:88`, with `index`. Endpoint: `Mutation.rollbackTimeline(input:)` (`SnapshotsGraphSchema.swift:382`), alias `rollback` (`SnapshotsGraph.swift:68-70`), with `sessionId` and `index`. `sessionId` is only in the endpoint. Results: the tool gives `checkpoint`, `isUnchanged`, `correction`; the field gives `Checkpoint` or null for the unchanged case. The main session decides.
- No test compares the snapshots verbs with the endpoint.
- Information: `snapshots` is not a catalog endpoint, and it keeps its own access rules (contract). The order of 2026-12-07 makes each verb that runs work refuse `external`. The design says if `rollbackTimeline` does that today.

## Siblings that read this
- SnapshotViewKit: `Sources/SnapshotViewKit/Model/TimelineDocuments.swift`.
- TestudoApp: `Sources/TestudoKit/Library/TimelineLibrary.swift`.
- FoundationModelsACPAgent: `Sources/FoundationModelsACPAgent/Agent/AgentHooks.swift:137` makes the endpoint; `RoutedACPAgent.swift:298`.

## Work
- [ ] Send the decisions to the main session: the shape of the take mutation, `sessionId`, `date` and `at`, the rollback result, the trust rule. Wait for the answer.
- [ ] Add the take mutation.
- [ ] Make each decided change on the decided side. An old name stays as an alias (contract rule 3).
- [ ] Add a conformance test that compares each of the 3 verbs with its field.

## Acceptance
- [ ] Each of the 3 verbs has a field with the same parameter names, the same aliases and the same result, or a stated exception with its reason.
- [ ] A test fails when a new snapshots verb has no field.
- [ ] The take mutation refuses a viewer with the trust `external`.
- [ ] The siblings above build before the push.