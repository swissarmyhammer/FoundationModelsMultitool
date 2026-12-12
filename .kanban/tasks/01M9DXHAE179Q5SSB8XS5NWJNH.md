---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9e6pbtxyx8fvk9pynqwrry2
  text: 'Done on main 78bc2df7 (full run 5006 tests). No gate gap: a fallback already gave [.change] on every path; the six now declare it. export session was already [.change], .tool.'
  timestamp: 2026-12-09T20:07:38.077637+00:00
position_column: done
position_ordinal: ffffffffff9280
title: 'Six change verbs may lack facts: disable/tag/untag mcp server, edit/tag/untag session'
---
From the Extras step 4 lane. The old `operationFieldProblems` check said these six operations "change something and declare no facts": `disable mcp server`, `tag mcp server`, `untag mcp server`, `edit session`, `tag session`, `untag session`.
- [ ] Read each operation's facts and its group field mark. If the group mark gives the facts (change, …) and the tool verb has none, the tool verb is wrong: a model call through the tool skips the gate's facts.
- [ ] Add the true facts to each one that lacks them, with a gate test that shows the judge sees `change`.
- [ ] Also: `export session` is a tool verb that no field mark runs (`Session.export` runs `read session`). Decide whether it is a `.tool`-only verb or needs its own mark.
#gate #sessions #mcp