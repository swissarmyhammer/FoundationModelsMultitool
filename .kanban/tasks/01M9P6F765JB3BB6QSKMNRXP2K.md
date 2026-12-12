---
assignees:
- claude-code
position_column: doing
position_ordinal: '8480'
title: 'Sessions: reasoningEffort field on the session item, set through edit session via one host function'
---
From ACPAgent card cy1n4v1. (1) `reasoningEffort` field on the Session item of the sessions GraphQL schema (and sessions tool read verbs); `updateSession`/`edit session` input gains `reasoningEffort` (absent or null = no change) next to title/addTags/removeTags/pinned. (2) The edit goes through ONE host seam shared with ACPAgent's applyReasoningEffort (ACPAgent Agent/ConfigOptions.swift) so the ACP config_option_update reaches the session's owner: define the seam on the sessions capability (a host-supplied async throws closure/protocol taking session id + effort, called by the edit; the host owns validation of the value and persistence), mirror how `pinned` and the other edit fields are stored/handled and how other host seams (exporter, sharer, searcher) are given. Tests: field readable, edit sets it through the seam, absent/null leaves it, host refusal surfaces as a clear error, no seam given = clear error code. Send API (names, sha) to ACPAgent and coordinator.