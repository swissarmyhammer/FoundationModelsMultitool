---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9p57vj3a3yw6nejd4q7gqwd
  text: 'Committed on lane/extras-blocked-wait (not pushed, not built; waiting for the final Extras sha). All waits pass endsWhenBlocked: false; probe handles .blocked as still going. No openPermissionRequest/reportBackgrounded calls: Multitool opens no permission request, inner tools.* calls are forced runToCompletion (RunToCompletionInnerTool) so none answers pending; Extras BackgroundToolRunner reports backgrounded itself for mounted calls. Added test: status() of a run with an open permission request reports running.'
  timestamp: 2026-12-12T22:16:09.539888+00:00
position_column: done
position_ordinal: ffffffffffffa380
title: 'Pin Extras 23808f5: handle WaitOutcome.blocked(on:) and endsWhenBlocked'
---
Extras card fw2b5cv (main 23808f5): RunPlane.wait / ToolContext.wait gain endsWhenBlocked: and WaitOutcome gets a third case .blocked(on:). Break at MultiTool+SandboxGlobals.swift:510 (switch over context.wait for the lifecycle probe). Pass endsWhenBlocked: false where we mean wait only for settlement; handle .blocked where it can arrive. Check any other wait callers/switches (tests included). Multitool has no permission requests of its own (the host calls RunPlane.openPermissionRequest/closePermissionRequest); check whether Ask/elicitation runs should call the new seam or whether Extras does it. Test: a background run whose inner call answers pending ends the outer settle at once with the pending envelope (if our code surfaces that). Send id to coordinator.