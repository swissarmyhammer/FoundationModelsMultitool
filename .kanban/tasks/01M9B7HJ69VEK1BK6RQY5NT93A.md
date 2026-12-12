---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n30cjq3jxcjhxt1qvf9gt0
  text: 'Closed (2026-12-12), the user''s decision: "Plain session id (Recommended)". Items keep sessionId: ID!; no reference across groups. The composer feature is not built.'
  timestamp: 2026-12-12T12:17:53.239065+00:00
position_column: done
position_ordinal: fffffffffffc80
title: 'Composer: a reference to an item of another group'
---
From the Needs Input design (coordinator, 2026-12-08): an `Elicitation` item would like `session: Session`, a link to an item of another group (the sessions group). Today each group selection goes to ONE package document, so a field cannot cross groups, and a copied type gives `typeClash`. For now, items give `sessionId: ID!`. LATER: design a composer feature for a reference across groups (for example a resolver that takes an id from one group's result and runs a second document on the other group), with Extras, and with its gate and its errors. Not now. #unified-namespace