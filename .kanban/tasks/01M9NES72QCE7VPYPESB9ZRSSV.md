---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nfbhjyt76cvkbjqd5wqgyr
  text: |-
    ### implement — changed
    - Package.resolved: MetadataRegistry 9608dfa65d0a0ef4d3e6f08fb0bac070fb880683 (other pins unchanged). Removed canSeeTarget/sessionNoun from SessionQuerySearcher.swift, docs in SessionQueryRequestReader.swift, call in SessionQueryRequestTests.swift. docs/GUIDE.md and docs/SECURITY.md had no text of it.
    - swift test --force-resolved-versions: 5115 tests, 395 suites passed, 1 known issue. Nested IntegrationTests built (copy folder FoundationModelsMultitool, root Package.resolved copied in as IntegrationTests/Package.resolved).
  timestamp: 2026-12-12T15:53:41.726073+00:00
position_column: done
position_ordinal: ffffffffffff9080
title: Move FoundationModelsMetadataRegistry to 9608dfa; drop canSeeTarget / TargetVisibility
---
Pin MetadataRegistry to 9608dfa (full id) in Package.resolved; delete every use of canSeeTarget / TargetVisibility with no replacement (and their tests); fix docs/GUIDE.md and SECURITY.md; nested IntegrationTests package must build. Proof: zero hits for canSeeTarget, TargetVisibility.