---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvjbrqmsqwaz6vthfag861
  text: DONE at 7757af7c (the Swift types say Snapshot). The words checkpoint in the model texts of the old snapshots verbs go with step 5 (branch step5-old-surface edits those files).
  timestamp: 2026-12-10T11:31:41.463695+00:00
position_column: done
position_ordinal: ffffffffffaa80
title: Swift types say Snapshot, not Checkpoint (the code and the SDL use one word)
---
Coordinator (2026-12-08): after the SDL rename `Checkpoint` → `Snapshot` (step 3b, branch step3b-files-snapshots-git-env), the Swift types get the same word.
Checked on main 7d8c2c1b: every `Checkpoint` type is INTERNAL to Multitool:
- `SnapshotCheckpoint` (Capabilities/Snapshots/SnapshotCheckpoint.swift:17);
- `SnapshotsGraphCheckpoint`, `SnapshotsGraphCheckpointsArguments`, `SnapshotsGraphCheckpointArguments` (SnapshotsGraphSchema.swift:20, :103, :109);
- the protocol `SnapshotCheckpointResult` (SnapshotsVerbResult.swift:41).
Extras and Router have no public Checkpoint type, and SnapshotViewKit, TestudoApp and ACPAgent name none of these types in their Swift code (0 files each). So the rename breaks no other package.
- [ ] Rename to `Snapshot…` (for example `SnapshotCheckpoint` → `SnapshotRecord`, if `Snapshot` alone clashes with a type of the module; check first), and the doc texts that say "checkpoint".
- [ ] The words "checkpoint" in tool texts that a model reads (the snapshots verbs) go with step 5, when those verbs go.
Planned for the step-5 window, as the coordinator asked; since it is internal, it can also go earlier with no break. #unified-namespace