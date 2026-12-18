---
depends_on:
- 01MA5RZR7A3XM0TEPPRYN7GERS
position_column: todo
position_ordinal: '8880'
title: 'Shell: one line formatter, one read of the output (D15)'
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **D15. Shell output lines are numbered in three places, and `run` reads the stored output twice.**
  - Implementation 1: `Execute.setOutput` (Shell/Execute.swift:703-711) gives `"N: text"`. `snippetValue` → `addWholeOutput` (207-266) reads every stored line a second time into `__wholeOutput`.
  - Implementation 2: `GetLines` (Shell/GetLines.swift:149) builds `"N: text"` on its own.
  - Implementation 3: the JS shim (MultiTool+ForgivingBindings.swift:394-399) strips `/^\d+: /` and builds `${n}: ${l}` again.
  - Differences: Today the report is a tail cut to the budget and the snippet gets the whole output from the second read. With D3 done, the first read already holds every line. The comments at Execute.swift:229 and ForgivingBindings.swift:32 speak of a "32-line tail" that no constant gives any more.
  - Fix: One line formatter (for example `LogLine.numberedText`) used by Execute and GetLines. The report carries the lines once, and the shim builds `lines` from them. Delete `addWholeOutput`'s second read and `wholeOutputField`.