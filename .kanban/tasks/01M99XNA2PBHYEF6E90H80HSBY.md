---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99ya9ggdrd9kn3f7rbwj4az
  text: |-
    ### Extras lane Q is on its main at 882b4e7 (2026-12-07)
    `RunPlane.awaitAnswer` checks a cancel in the same actor step as the add (a cancelled task adds no question, sends no event, throws `CancellationError`); a cancel while it waits ends the question through the same path as `endElicitation(_:with:)`, with `.cancel(reason: RunPlane.taskCancelledReason)` (public: "the asking task was cancelled"), posts the end, then throws `CancellationError`; an answer that came first is returned. `ToolContext.elicit` throws `CancellationError` on a cancel; its doc says a caller needs no wrapper.

    Plan: a lane of its own AFTER lane F (sandbox-shared-aliases, pin 159959b) is on Multitool main. Pin Extras to its main (882b4e7 or newer). Between 159959b and 882b4e7 also: 418e1fd (paging: an alias root field is the same list; the Trash search corrective; the list filter part), c178ffa (one shared table of the noun trash; emptyTrash takes a required input), 48b31af (one shared text for a host with no facts file; `edit <noun>` requires addTags/removeTags) — adopt each break. Then remove `elicitEndingOnCancel`, map `CancellationError` of elicit to the cancel result (reason: decide between handlerCancelledReason and RunPlane.taskCancelledReason), keep the bound-run tests green, add the case of a cancel just before the question, correct the doc of answerElicitation.
  timestamp: 2026-12-08T04:24:16.144497+00:00
position_column: done
position_ordinal: ffffffffd480
title: Drop the cancel wrapper of a bound-run question when Extras' awaitAnswer ends on a cancel
---
From card 01M9728R6Q6CQDPVFSSM9D5XDD (2026-12-07). Multitool's `answerElicitation` wraps `ToolContext.elicit` in `elicitEndingOnCancel`, which ends the question with `ToolContext.endElicitation(_:with:)` on a cancel. A narrow gap stays: a cancel after its check and before `RunPlane.awaitAnswer` adds the question cannot find it.

Extras agreed (its lane Q): in `awaitAnswer`, the actor step that adds the question checks `Task.isCancelled` first (cancelled: no add, no event, `CancellationError`); the answer wait sits in `withTaskCancellationHandler`, and a cancel ends the question with a cancel reason through the same path as `endElicitation(_:with:)` (the same events), then throws `CancellationError`.

- [ ] When Extras sends the id: pin it; remove `elicitEndingOnCancel` (Multitool's wrapper) and let a `CancellationError` of `elicit` give the cancel result.
- [ ] Keep the tests `aCancelOfTheHandlerEndsTheQuestionOfABoundRun` (server cancel and disconnect) green; add the case of a cancel just before the question (now deterministic in Extras).
- [ ] Correct the doc of `answerElicitation` (the gap is closed). #mcp #extras