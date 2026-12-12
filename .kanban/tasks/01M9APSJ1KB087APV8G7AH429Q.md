---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n22hkp9mar1ez86gh1xtnn
  text: 'Closed by the sweep (2026-12-12): SessionSearchRequest and SessionTranscriptSearcher no longer exist in Sources or Tests; the one search port is SessionQuerySearcher.search(_ request: SessionQueryRequest) (SessionQuerySearcher.swift:81), used at SessionsTool.swift:161 and SessionsGraphSchema.swift:34. Landed with the unified search before step 5 (main 33af7a70 has it). Not checked here: ACPAgent''s own refusal of the removed port and the break note, which are on ACPAgent''s board.'
  timestamp: 2026-12-12T12:01:35.350133+00:00
depends_on:
- 01M9AP87EF4AFZW3BHE5Q8WZR9
position_column: done
position_ordinal: fffffffffff180
title: Remove the first search port search(SessionSearchRequest) from SessionTranscriptSearcher
---
Coordinator decision F1: a host gives the session search through `SessionQuerySearcher` (SessionQuerySearcher.swift:56). ACPAgent's `AgentTranscriptSearcher` conforms to it now (2026-12-08), and its old first port `search(SessionSearchRequest)` throws `TranscriptSearchPortError.firstPortRefused`, because Multitool never calls it for a `SessionQuerySearcher`.

- [ ] Check that no host gives only the first port. Ask TestudoApp, and check each conformer in the sibling packages.
- [ ] Make the searcher type `any SessionQuerySearcher` (SessionsGraph.swift:220, :296, :376; SessionsGraphSchema.swift:34; SessionsTool.swift:141; SessionsToolContext.swift:22, :58; SessionsToolSearchOperation.swift:197). Remove `search(_ request: SessionSearchRequest)` (SessionTranscriptSearcher.swift:67), and remove `SessionSearchRequest` and its reader where nothing else uses them.
- [ ] This is a break for each host: send it with the old and new line to ACPAgent and TestudoApp before the push. After the merge, tell foundationmodelsacpagent-76, which then deletes its refusal.
- Order: after card 01M9AP87EF4AFZW3BHE5Q8WZR9 (the pages), because both touch SessionSearchRequestReader. #sessions