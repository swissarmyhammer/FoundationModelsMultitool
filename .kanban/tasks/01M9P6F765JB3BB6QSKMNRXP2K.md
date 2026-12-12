---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9p70e40a7pjep6jn350srj6
  text: 'Research: SessionSummary and SessionDirectory are owned by FoundationModelsExtras (pin owned by another lane), so the record cannot carry the effort. Decision (coordinator-agreed with ACPAgent): one host protocol SessionReasoningEffortHost { reasoningEffort(of:) -> String?; setReasoningEffort(_:of:) -> String (stored, normalized) }, given like the other host seams through SessionsTool.init / SessionsGraph.endpoint (MultiTool.Builder.withSessions(tool) takes the tool, so the Builder needs no change). No stored copy; field reads live; no host = null on read, REASONING_EFFORT_UNAVAILABLE on set; host failure = REASONING_EFFORT_FAILED. A recording wrapper puts each successful set into the change feed (the directory sends no event for it). Worktree FMM-session-effort, branch lane/session-reasoning-effort.'
  timestamp: 2026-12-12T22:47:03.552606+00:00
position_column: done
position_ordinal: ffffffffffffa480
title: 'Sessions: reasoningEffort field on the session item, set through edit session via one host function'
---
From ACPAgent card cy1n4v1. (1) `reasoningEffort` field on the Session item of the sessions GraphQL schema (and sessions tool read verbs); `updateSession`/`edit session` input gains `reasoningEffort` (absent or null = no change) next to title/addTags/removeTags/pinned. (2) The edit goes through ONE host seam shared with ACPAgent's applyReasoningEffort (ACPAgent Agent/ConfigOptions.swift) so the ACP config_option_update reaches the session's owner: define the seam on the sessions capability (a host-supplied async throws closure/protocol taking session id + effort, called by the edit; the host owns validation of the value and persistence), mirror how `pinned` and the other edit fields are stored/handled and how other host seams (exporter, sharer, searcher) are given. Tests: field readable, edit sets it through the seam, absent/null leaves it, host refusal surfaces as a clear error, no seam given = clear error code. Send API (names, sha) to ACPAgent and coordinator.