---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9p7cncwrvn1q84qza8qc4zc
  text: |-
    ### implement — stuck
    - Call sites, docs/GUIDE.md and 4 test files changed on lane/elicitation-source, Extras pinned df6d90566aaff11435ce033fda55bab5d72e71d9. SessionsGraphChangesTests:735 is PendingElicitation.source (unchanged type), no edit needed. We do not use GraphQLNameHints.
    - Full run fails to BUILD in the dependency FoundationModelsRouter (pinned 042b38a0, and its main a52be70e): Session/RoutedSessionActorElicitationRecord.swift:121 `request.typedSource ?? .host`. Router must change to `request.source ?? .host` and be re-pinned here before this card can be green.
  timestamp: 2026-12-12T22:53:44.220749+00:00
- actor: claude-code
  id: 01m9pa0ygkfbrfg1gj2vbd67vs
  text: |-
    ### implement — changed
    - Rebased on origin/main. Pins: Extras df6d90566aaff11435ce033fda55bab5d72e71d9, Router f7220cf8c4209b40218c8ed60e585a92dbfc7009, MetadataRegistry d6b497e1ec6f0e119642c0655ef6de80df8cbae0 (needed by Router f7220cf8: MetadataSearcher trashGroup).
    - Removed the free-text source assertions from the URL-flow, mcpServers and ask tests.
    - Full run: 5179 tests in 406 suites passed.
  timestamp: 2026-12-12T23:39:46.067895+00:00
position_column: done
position_ordinal: ffffffffffffa680
title: 'Extras df6d905 rename: ElicitationRequest.source is ElicitationSource? (typedSource removed)'
---
Extras card 46xefmk (main df6d905): free-text `source: String?` of ElicitationRequest REMOVED; `typedSource` is now `source: ElicitationSource?` (property, both init parameters, Codable key; wire form {kind,name}); internal withTypedSource -> withSource; relayed(by:askedBy:) unchanged. Fix call sites in AskQuestion.swift:105/123, MCPServer+Elicitation.swift:241/258, MCPServersTool.swift:64 and tests (RunBindingTests:144, AskToolTests:125, MCPServersToolTests:565, MCPElicitationTests+URLFlows:144/164, SessionsGraphChangesTests:735 and any more), doc comments mentioning typedSource. Also GraphQLNameHints has a Subscription position now (393764d): check nothing breaks. Pin the final sha Extras sends (df6d905 unless a later final); same id as ACPAgent.