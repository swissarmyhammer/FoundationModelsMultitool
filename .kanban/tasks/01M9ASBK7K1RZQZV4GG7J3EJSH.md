---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ayw44sk6byhkxxyw5cawwc
  text: 'Extras 1f5ad41 (2026-12-08): the verb families start=run=use and read=fetch=open are ONE shared table, `VerbFamilies`. The GraphQL name match uses it at the root and in a group, and the tool resolver uses it too. Take it at the next pin move after the session Trash pin. Then remove the local `WebNames` fetch/open table of the web noun tool lane and any local copy of these aliases (for example the shell verbs in the JS preamble).'
  timestamp: 2026-12-08T13:53:14.905932+00:00
- actor: wballard
  id: 01m9fvj1e98rtapzd90hdmrqp6
  text: 'Waits for the step 5 lane (branch step5-old-surface): the card removes the family aliases in ShellNames.swift (runVerbAliases still has start, use) and MultiTool+ForgivingBindings.swift (shellVerbs), and that lane edits both files. Still real on origin/main a7a795e6: WebNames still states read: [fetch, open]; Extras VerbFamilies is on the pin and OperationResolver applies it.'
  timestamp: 2026-12-10T11:31:30.889180+00:00
- actor: claude-code
  id: 01m9nf9bkatjtjbj98mg5bf3ds
  text: 'Implemented on lane-find (commit 94e99e8b). Removed ShellNames start/use and WebNames fetch/open; VerbSynonyms.rows now adds VerbFamilies.family(of:) so code mode (tools.shell.start, tools.web.fetch) still binds. Note: the JS preamble row at ForgivingBindings ~:354 named on the card is not a family copy any more (the preamble reads VerbSynonyms rows); the only local copies were the two tables. Tests: VerbFamilyAliasTests (fetch web / open web resolve to read web, start/use shell, code mode, repeatedAliases empty for every noun table).'
  timestamp: 2026-12-12T15:52:30.058901+00:00
position_column: done
position_ordinal: ffffffffffff9280
title: 'The verb families start=run=use and read=fetch=open: use the Extras shared table'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. The families go into the Extras standard table as action aliases (foundationmodelsextras-4c, 2026-12-08).
DEPENDS ON: the Extras id of the family table.
- [ ] Our noun tables (FileNames, ShellNames, the web and snapshots tables, SessionNames) take the families from the Extras table, with no copy of the lists.
- [ ] Remove each local copy of these aliases that the shared table replaces (for example the shell verbs in the JS preamble, MultiTool+ForgivingBindings.swift:354).
- [ ] Tests: `use shell`, `start shell`, `fetch web` and `open web` resolve. #unified-namespace #aliases