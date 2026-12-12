---
comments:
- actor: wballard
  id: 01m9ejksyw3rpyb6nf2dv2frv5
  text: 'Shape: /tmp/sah-shared/extras-person-notice-api.md (PersonNotice, ResolverNotices.noteModelChange, notices(inResponse:)). Our parts: (1) the composer keeps extensions.notice of each package response, sets inGroup(groupPath), and carries the list into the composed response; (2) the tools.graphql snippet binding keeps it, and the host gets each notice of an inner call one time through a seam (asked Extras for a shared ToolContext seam); (3) our own mutation resolvers note model changes (mcpServers add/edit/enable/disable/trash/restore; sessions changes).'
  timestamp: 2026-12-09T23:35:57.148065+00:00
- actor: wballard
  id: 01m9enzc9xk1zvp3gds3e6dxm8
  text: Done on main 4b347ac6 (Extras 9cbb447; full run 5131 tests; review PASS). mcpServers and sessions mutations note model changes (added, turnedOn/Off, changed, movedToTrash, putBack, deletedForGood for emptyTrash). The composer carries extensions.notice with inGroup(path) in document order; the sink gets each notice one time (Extras posts at the change; the composer posts nothing). Snapshots, files and git make no notice (D100 c).
  timestamp: 2026-12-10T00:34:42.109798+00:00
position_column: done
position_ordinal: ffffffffff9c80
title: A graphql call from runCode keeps each extensions.notice for the host (D78 c)
---
From the coordinator: a control of the user was lost at step 3. D78 (c): a model's change of a rule shows to the person as a notice in the session. A model's change now goes through graphql; Extras defines one shared extensions.notice on the mutation response (shape to come), and ACPAgent shows it. Today tools.graphql in runCode gives a snippet only data (graphQLData(of:) drops extensions), so the notice is lost.
- [ ] The host gets each extensions.notice of a graphql call that a snippet made, through a result seam for the host (not a value in the snippet's own result), for the direct graphql tool and for the binding alike.
- [ ] Test: a snippet runs a mutation whose response has a notice; the host's seam gets it exactly one time.
- [ ] Tell foundationmodelsacpagent-76 the seam's name.
Starts when Extras sends the notice shape. #graphql #runcode