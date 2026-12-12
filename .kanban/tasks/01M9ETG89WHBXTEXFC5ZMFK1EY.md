---
comments:
- actor: wballard
  id: 01m9ewvsd781yw2c5j0gybwkhs
  text: 'Done on main a4664b85: ComposedGraphQLGate.init requires checks:, isChildRun:, sessionGroups: and folderCheck:; ComposedGraphQLEndpoint.init and the composed execute/subscribe require the gate. The doctor and the graphql tool''s endpoint build state refusingEachGroup. No ACPAgent or TestudoApp line breaks.'
  timestamp: 2026-12-10T02:35:04.487526+00:00
position_column: done
position_ordinal: ffffffffffa380
title: 'ComposedGraphQLGate.init has safety defaults (checks: [], isChildRun: false)'
---
From the safety lane (ac254332): our own ComposedGraphQLGate.init still defaults checks: [] and isChildRun: false. A host that forgets them runs a child run as a root run with no rule checks. No safety default: make both required, and state them at each site. A named break for ACPAgent and TestudoApp (send the lines). #security #break