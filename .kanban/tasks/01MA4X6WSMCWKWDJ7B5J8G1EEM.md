---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffc480
title: 'Move to Extras 62aed1a: startedBy: ULID? becomes parent: SessionParent'
---
Extras main 62aed1a0 removed `startedBy: ULID?` for `parent: SessionParent` (`.root` | `.session(ULID)`), card ^zq9dm8z, user rule: no nil-with-meaning in runtime structures. SessionStartRequest / SessionImportRequest take `parent:` (required, before `requestedByClient:`); SessionSummary `.parent` replaces `.startedBy`; SessionQuery `parent: SessionParent?` replaces `startedBy:` (`startedBy: id` → `parent: .session(id)`). Update Package.resolved to the new Extras and move each use in Capabilities/Sessions (SessionsToolChangeOperations ~78/117 and others). If the build complains about qwen4Exp or mlx-swift revisions: `swift package update mlx-swift-lm FoundationModelsCluster mlx-swift`.