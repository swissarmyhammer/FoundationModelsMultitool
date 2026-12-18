---
depends_on:
- 01MA5RZQ1B9QQECFTB594B3F6P
position_column: todo
position_ordinal: '8780'
title: 'Snapshots: take/rollback one path (D10 + N40)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **D10. Snapshots: take and rollback are written twice (op vs `takeSnapshot` / `rollbackSnapshot`).**
  - Op: TakeSnapshot.swift:44-49 and RollbackSnapshot.swift:55-60 → `SnapshotsContext.perform` (SnapshotsContext.swift:79-95). It takes the key and owner from `HookSession.current`, calls `store.take`/`rollback`, turns an error into an in-band correction, and shapes the result with `modelCheckpoint` (40-46).
  - GraphQL: SnapshotsGraphCatalog.swift:217-223 and 236-243 → `rollback`/`changeTimeline` (SnapshotsGraphSchema.swift:223-266). It uses `sessionKey(sessionId)`, the owner from `liveOwner` (`storeOwner(sessionId) ?? sessionId`), a `requireAvailable` pre-check (:327), and coded errors. It shapes the result with `SnapshotsGraphSnapshot.init`, whose owner mapping (208-210) is a copy of `modelCheckpoint`'s.
  - Differences:
    - The op has no live-owner mapping after a model switch, and no `requireAvailable` check.
    - A call with no session gives a correction in the op and `NOT_FOUND` in GraphQL.
    - `RollbackSnapshotOperation` is named as the identity of the mutation (SnapshotsGraphGroup.swift:93-96), but the mutation does not call it.
  - Fix: Move `changeTimeline` into `SnapshotsContext` as the one path. The op resolves its session from `HookSession.current`, calls it, and turns the coded error into its correction. Share one owner mapping.
- [ ] **N40.** The snapshot argument `sessionId` has one `nil` with two meanings.
  - It means the caller session in SnapshotsGraphCatalog.swift:66 and every session in SnapshotsGraphChanges.swift:274, where the code still falls back to the call session first (:286).
  - Enum: `SnapshotScope { case caller; case allSessions; case session(String) }`.
  - Resolve in the resolver.