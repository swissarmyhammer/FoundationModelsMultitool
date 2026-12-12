---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99szxkvh8k44ncxbkb7f51q
  text: |-
    ### Lane D state (2026-12-07)
    - Done on branch message-edit-read 352d8aa2 (not on main): the tool op `edit message` (id, sessionId, read: true, upTo) on Router markRead; the endpoint `Mutation.updateMessage(input: UpdateMessageInput) -> [Message!]!`, alias `editMessage`; an external client gets EXTERNAL_CLIENT_READ_ONLY; the agent may mark only its own session. 16 new tests (each red first); filtered run 960 green.
    - Change: `id` is no longer an alias of `inReplyTo` in `reply message` (id is the message key now).
    - OPEN, blocked: the removal of `read inbox`. `list messages` does not exist, so the tool would have no way to read the inbox. Waiting for the coordinator: add `list messages` and `show message` to this card, or do the message-noun step of 01M98APTVSZE603RZFE4RAPJZJ first. Also open: may a device mark the messages of any session it can see?
    - Then: one retiredOps row with a corrective that names list messages + edit message; the texts that name readInbox; the known issue `SessionsConformanceTests.readInboxIsAStatedName` goes.
  timestamp: 2026-12-08T03:08:41.979873+00:00
- actor: claude-code
  id: 01m9ap98ywtz8g3n81xtc0z34y
  text: 'Coordinator decisions (2026-12-08). D1: `list messages` and `show message` go on this card now. `read inbox` stays an alias of `list messages` until ACPAgent and TestudoApp have moved. Then it goes on its own card, and no old forms stay after that. D2: a mark as read is one state for the account, on each device. The coordinator asks the user; until the user decides, the rule is behind one function.'
  timestamp: 2026-12-08T11:23:08.636896+00:00
- actor: claude-code
  id: 01m9apc3bghcsjgjsr6fq621g8
  text: 'D2 DECIDED by the user (2026-12-08): "Yes, one state for the account". A message that is read on one device is read on each device. The one function keeps this value as a decided rule.'
  timestamp: 2026-12-08T11:24:41.200817+00:00
- actor: claude-code
  id: 01m9apvag3sgn8zrmmhctda550
  text: 'HOLD (coordinator for the user, 2026-12-08): add no new tool operation, and merge no lane whose main content is new tool operations, until the decision on GraphQL fields comes. This lane now does only the GraphQL side (Query.messages, Query.message). The branch already has the tool verb `edit message` (352d8aa2), which is not removed. Before the merge, ask the coordinator whether that verb may go to main.'
  timestamp: 2026-12-08T11:33:00.035308+00:00
position_column: done
position_ordinal: ffffffffd980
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