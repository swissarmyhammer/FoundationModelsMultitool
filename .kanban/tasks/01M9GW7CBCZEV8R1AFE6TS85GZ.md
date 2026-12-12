---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gys49y7t9a3nxg8h5rst6h
  text: |-
    ### review — findings
    - evidence: app head b54afa80 (not to be taken). 4 bypasses: messages(filter:) passes a read message deny; addShare returns the link in SHARE_EXISTS despite show share deny; session.importedFrom.sourceTitle and searchSessions.externalSessions pass a read external session deny
    - coordinator: (a) effective arguments with defaults: Extras gets a card, with a branch for the app's Extras pin 96d8a91c; (b) a nested check carries only an id it can prove, else an id-scoped rule selects it; (c) a message in a transcript needs read message too
    - next: fix on both branches, then one security review of the app branch's whole diff from 0d7d35bd
  timestamp: 2026-12-10T21:47:03.358108+00:00
- actor: claude-code
  id: 01m9h15y67dxycx6yqyst9pqza
  text: |-
    ### review — clean
    - evidence: main 05617095 (full run ib-full: 5460 passed, 1 known issue); unknownfacts-app 723936ae (ibapp-full3: only the known-state INVALID_QUERY failures)
    - review: independent reviews of the fix and of the app branch's whole diff from 0d7d35bd; its findings in this card's scope are fixed (723936ae came after the review); the folder-rule bypass is ^x8gjq51
    - open: effective arguments with defaults, and nested ids for a host that calls GraphQLGate itself: Extras
  timestamp: 2026-12-10T22:29:00.231870+00:00
position_column: done
position_ordinal: ffffffffffd080
title: 'SECURITY: Query.inbox and Query.message of the sessions group skip the rule gate (marks with no operation)'
---
From ACPAgent's second security review of bcffe304: Capabilities/Sessions/SessionsGraphMarks.swift:115-118 marks Query.inbox and Query.message with no operation, and GraphQLGate skips such query fields. A person's rule on `sessions read inbox` does not stop `graphql { sessions { inbox } }`; Message.text is checked only as read message / read session; message metadata not at all.

- [ ] inbox is marked `read inbox`, message is marked `read message`.
- [ ] A test: a deny rule on each refuses the query.
- [ ] Every other query field (every group) with a mark with no operation is found, and marked or listed with the reason.
- [ ] On main and on unknownfacts-app. #security #graphql #sessions #rules