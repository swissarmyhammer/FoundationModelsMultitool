---
comments:
- actor: claude-code
  id: 01m9nj4qfemapq3cj00k704d66
  text: |-
    ### implement — changed
    Design: neither (A) nor (B) literally. (A) (no wait, a snippet runs inline to completion) breaks the hand-back: a snippet that waits for a person (tools.ask, MCP elicitation), a background shell run, or runs for hours would hold the model for its whole length instead of answering a pending envelope + mail. So the hand-back stays. But Extras already makes each host state the settle period on MountSite (required, no default) and every other background tool reads it; the MultiToolConfiguration copy was a redundant second number. Removed: MultiToolConfiguration.inlineSettleGrace, defaultInlineSettleGrace, init param, MultiTool.inlineSettleGrace override, RunBinding.ambient(settlingWithin:) (now ambient()). BackgroundTool default reads the host value. Tests state the period on the session (inlineSettleGrace: 0 on stub session/MountSite or context.settling(within:)). ACPAgent must: pass NO grace to MultiToolConfiguration (init(executionTimeLimit:) only), and state its own inlineSettleGrace (with its source) on the MountSite/SessionConfiguration it already must state. Commit 87b62243. Full run on merged head: 5099 tests, 398 suites, passed.
    step: implement
    outcome: changed
  timestamp: 2026-12-12T16:42:24.110333+00:00
position_column: done
position_ordinal: ffffffffffff9980
title: MultiToolConfiguration.defaultInlineSettleGrace (6 s) goes when ACPAgent's measurement gives a sourced number
---
Coordinator, 2026-12-09: keep MultiToolConfiguration.defaultInlineSettleGrace = 6 s as it is now (a named constant, source Extras c18a9aa, pinned by a test; a4664b85); no host break for it today. It changes ONE time: when ACPAgent's measurement card gives a number with a source, the host states it, and this default goes (the parameter becomes required). #numbers