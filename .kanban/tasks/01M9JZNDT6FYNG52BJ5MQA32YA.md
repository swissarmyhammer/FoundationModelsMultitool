---
assignees:
- claude-code
position_column: todo
position_ordinal: ff8a80
title: 'graphql: a document over a limit is refused with the message about a secret field'
---
Reported by ACPAgent (2026-12-11, seen from Multitool 33af7a70; check on current main): a model's graphql document that is over a document limit gets the SECRET_VALUE_REFUSED text, so the model gets the wrong correction. The refusal of the limit must come first.

- [ ] Red test for each model door with a document over each limit.
- [ ] The answer names the limit; the secret check still fails closed for a document that is in the limits.

#graphql