---
assignees:
- claude-code
position_column: todo
position_ordinal: a480
title: Edit message marks messages read, and read inbox goes away
---
## Why
Decision of the coordinator (2026-12-07, option A on 01M98APTVSZE603RZFE4RAPJZJ): `read inbox` stays until a mark of SOME messages exists. Extras dec6769 has `SessionDirectory.markRead(_:of:)` with `SessionMessageMark` (`.message`, `.throughMessage`); the Router form comes next.

## Work
- [ ] `edit message` (`id`, `sessionId`, `read: true`, `upTo`) and `updateMessage(input:)`, through `markRead(_:of:)` (`upTo` = `.throughMessage`). `read: false` is refused.
- [ ] `read inbox` goes away in the same step; a call of it gets a corrective that names `list messages` and `edit message` with `upTo: true`.
- [ ] Until this card is done, `read inbox` is a stated name in the conformance list, with this card as its reason.
- [ ] Texts: `list messages` says to mark the handled messages, else each one can start a turn.

Waits for: the Router form of `markRead(_:of:)` (its commit id).