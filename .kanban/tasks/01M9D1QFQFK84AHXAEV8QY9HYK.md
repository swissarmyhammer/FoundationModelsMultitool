---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffff8a80
title: 'The silent cuts: grep skipped files, the ledger cap, the sample note, the near misses (main 49ca32a2)'
---
Step 1 of the no-source numbers design. It was done on main 49ca32a2 (full run 4853 tests; review PASS before the last decision):
- grep: binary means a NUL anywhere, and `skipped` names every skipped file with its reason on each grep surface;
- the ToolReturnLedger has no 512 cap;
- SampleSnippet gives a note when the attempts run out;
- EditMatch near misses: up to 10, with a count of the rest.
There is no public API change and no host break.