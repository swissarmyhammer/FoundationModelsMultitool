---
assignees:
- claude-code
depends_on:
- 01M9AP87EF4AFZW3BHE5Q8WZR9
position_column: todo
position_ordinal: b580
title: Remove the first search port search(SessionSearchRequest) from SessionTranscriptSearcher
---
Coordinator decision F1: a host gives the session search through `SessionQuerySearcher` (SessionQuerySearcher.swift:56). ACPAgent's `AgentTranscriptSearcher` conforms to it now (2026-12-08), and its old first port `search(SessionSearchRequest)` throws `TranscriptSearchPortError.firstPortRefused`, because Multitool never calls it for a `SessionQuerySearcher`.

- [ ] Check that no host gives only the first port. Ask TestudoApp, and check each conformer in the sibling packages.
- [ ] Make the searcher type `any SessionQuerySearcher` (SessionsGraph.swift:220, :296, :376; SessionsGraphSchema.swift:34; SessionsTool.swift:141; SessionsToolContext.swift:22, :58; SessionsToolSearchOperation.swift:197). Remove `search(_ request: SessionSearchRequest)` (SessionTranscriptSearcher.swift:67), and remove `SessionSearchRequest` and its reader where nothing else uses them.
- [ ] This is a break for each host: send it with the old and new line to ACPAgent and TestudoApp before the push. After the merge, tell foundationmodelsacpagent-76, which then deletes its refusal.
- Order: after card 01M9AP87EF4AFZW3BHE5Q8WZR9 (the pages), because both touch SessionSearchRequestReader. #sessions