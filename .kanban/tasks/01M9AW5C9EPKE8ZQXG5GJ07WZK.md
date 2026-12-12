---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nmqn82b5p1kstjwnn35kdp
  text: '2026-12-12: sent to the owner of the skill texts, session skills-8b (repo swissarmyhammer/skills: skills/, agents/, _partials/house-rules.md, profiles/), with /tmp/sah-shared/multitool-snippet-forms-2026-12-12.md and the list of changes (no anchors, find=search, web read writes a file, fullText promise, no shell cap, read inbox gone). The FoundationModelsSkills package is only the engine and has nothing to update.'
  timestamp: 2026-12-12T17:27:41.570413+00:00
depends_on:
- 01M9ASBAWEH0DKG1K15W26F6H2
- 01M9ASB7YW2KS11EKWW8028K8E
position_column: done
position_ordinal: ffffffffffff9e80
title: Send the exact snippet forms of the shell and files noun tools to the skills draft (tool-surface 0c1f7ac)
---
Coordinator (2026-12-08): the skills repository draft branch `tool-surface` (0c1f7ac) writes the new calls. When the shell and files noun tool lanes merge, send the coordinator (swissarmyhammer-f0) the exact forms, as text:
- [ ] the snippet form of shell run: is it `tools.shell.run({ command })`? Give the exact path and the argument names;
- [ ] the argument names of shell `read` (line number, range) and shell `search` (text or regular expression);
- [ ] the argument names of files `edit` (text, edits, patch) and files `write` (path, text).
Read the forms from the merged code and its tests, not from the cards. #unified-namespace