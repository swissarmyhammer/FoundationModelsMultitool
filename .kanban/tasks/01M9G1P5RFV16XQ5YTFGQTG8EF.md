---
comments:
- actor: wballard
  id: 01m9g39r7cb6vs4tzqt42q4475
  text: 'Decided with the registry: its syntaxText leaves out ''Keys:'' when the list is empty, and adds ''A date is YYYY-MM-DD.'' whenever a date row is in the output. Our texts change with it when we switch; the goldens follow.'
  timestamp: 2026-12-10T13:46:47.916564+00:00
- actor: wballard
  id: 01m9g5wesryta90a8ag725c6a5
  text: Registry main 97d9e3b has SearchQuery.syntaxText(keys:dateKeys:) (548 tests). Asked it to also remove duplicate keys; pin its next main id. READY at the next free turn.
  timestamp: 2026-12-10T14:31:58.008690+00:00
- actor: wballard
  id: 01m9g666rajrk24q7yqccee4e4
  text: 'Registry main a359ea0 (549 tests): syntaxText names each key once (first place), no Keys: part when empty, the date rule with a date row. Pin a359ea0. READY at the next free turn.'
  timestamp: 2026-12-10T14:37:17.450774+00:00
- actor: wballard
  id: 01m9gamtbx9k0enq3x36e47qyv
  text: Done on main 6867c245 (registry a359ea0; full run 5318; review PASS). Every filter text uses SearchQuery.syntaxText; our CatalogListFilter copy and its copy test are gone; no text changed. The new registry parser accepts an unfinished query end (c4bcd92), so five test inputs put the error in the middle.
  timestamp: 2026-12-10T15:55:10.589619+00:00
position_column: done
position_ordinal: ffffffffffc180
title: Use the registry's SearchQuery.syntaxText(keys:dateKeys:); CatalogListFilter's copy goes
---
The registry's card a90v1k7 adds public SearchQuery.syntaxText(keys:dateKeys:) with the same text as our CatalogListFilter.syntaxText (64d7618d). When the registry sends its main id: pin it, use its function at each list filter text, remove our helper and the word-for-word copy test (ListFilterTermsTests keeps the term checks). Waits for: the registry's main id. #search