---
assignees:
- claude-code
attachments:
- 01M977G807FJGDMAM6WFPX4AAZ-external-feed-sequences.zip
- 01M977G87W3Q53AKM03B82T8FM-differences.txt
comments:
- actor: claude-code
  id: 01m988esdwfabvejqehhw1fn8m
  text: |-
    Decision of the coordinator after the fifth review of ^aphff0e: the filter of externalSessionChanges is removed. The feed never drops a row that the client can see because of a compare with an earlier state. Each row that the host sends goes to an external client, with only the continued sessions that it can see, as main does. A client can get a row that its state already has.
    The rest that this card now holds: when a hidden session continues a row, the host sends the row again, and an external client gets the row with no different field. The client can thus learn that something that it cannot see changed the row, for example a hidden continue. It never gets the id of the hidden session, and it loses no row.
    The two failures of the fifth review (a row that goes back to an earlier value, with a combining host or between the two reads of the start) and the missing first event cannot occur any more: there is no compare and no read at the start. docs/SECURITY.md says this in the section "What the feed of the external sessions does not hide". The known issue test and the program of 1850 sequences are gone with the filter.
  timestamp: 2026-12-07T12:43:00.412960+00:00
position_column: done
position_ordinal: ffffffffe580
title: An external client learns that something hidden changed an external session row
---
## What stays open
The feed externalSessionChanges gives each row that the host sends to an external client, with only the continued sessions that the client can see. It drops no row (decision after the fifth review of the card 01M96XR0Q8ZDR33ZGNFAPHFF0E). When a hidden session continues an external session, the host sends the row again, and the client gets the row with no different field. The client can thus learn that something that it cannot see changed the row, for example a hidden continue. It never gets the id of the hidden session, and it loses no row.

- The old filter and its rare sequences (the 1850 sequences, the known issue test) are gone. The two attachments are the record of that old state only.
- Main sent the same event for each hidden continue, so this rest is not new.

## State of the decision
Decision of the user (2026-12-07): "Accept the rest". An external client can learn that a hidden external session probably continued, with no id and no content. A visible row can also come because something hidden changed. The rest stays written in docs/SECURITY.md and on this card, for a later design.

## The design that closes it
The design F4 (accepted by the coordinator) moves externalSessionChanges to the keyed change log of Extras (its card 01M97721AY18Q93AQS5BZWBCV2), with a cursor, and a change that means "read again".
- The host gives continuedBy in a change that only adds a continued session.
- The endpoint appends such a change with the key of the continued session only, and not with the key of the file. Only a client that can see the continued session gets it.
- Extras first gives the removed files and the predicate audience, then ACPAgent gives continuedBy, then this repository.

## Evidence that this card needs
- [ ] docs/SECURITY.md says in exact words what an external client can learn today (the section "What the feed of the external sessions does not hide").
- [ ] A test shows that a hidden continue gives the row with no id of the hidden session (SessionsGraphHiddenSessionTests).

## Acceptance
- [ ] After F4, a hidden continue gives an external client no event, and a client that can see the continued session gets one.
- [ ] A test with a client that cannot see the continued session and a client that can see it shows both.
- [ ] docs/SECURITY.md no longer names this rest.