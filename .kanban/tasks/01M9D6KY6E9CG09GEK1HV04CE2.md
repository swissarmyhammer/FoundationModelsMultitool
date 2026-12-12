---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9dmqtx0tszk0q1ngreq9t1k
  text: |-
    Five numbers are done on main f671fb42 (full run 4985 tests; review PASS):
    - the MCP coalesce window is gone (it coalesces on an event);
    - the JSC watchdog poll is 0.1 s, with its source (Nielsen 1993, 0.1 s feels instant), because the JSC API has only a poll;
    - `EditEngine.contextRadius` is gone (the context grows until the candidates differ);
    - `BraveHTMLProvider.shortParagraphLength` is gone;
    - the `LibGit2MergeTarget` weights became an ordered MergeRank.
    THREE wait for a decision (sent to the coordinator):
    - the heartbeat 30 s: needs a hold in Extras' ToolContext;
    - the EditMatch thresholds 0.85/0.10: recommendation, a fuzzy match never applies; it gives no-match with ranked near misses;
    - the FallbackParserPlugin chunk of 20 lines: recommendation, split by paragraph, and replace the Rust goldens.
  timestamp: 2026-12-09T14:53:51.904696+00:00
- actor: claude-code
  id: 01m9dv71ad6f5tgnpqs7c2q6ac
  text: |-
    Two decided numbers are done (full run 4995 tests on b41db0c8; review PASS):
    - main f8849fa1: FallbackParserPlugin cuts by paragraph; `chunkLineCount` 20 is gone, and the four text goldens are worked out by hand.
    - main b41db0c8: a fuzzy match never applies, and the first/last-line anchor rung goes too (it does not compare the middle lines). Both give noMatch with ranked near misses. The 0.85 / 0.10 / 1e-4 numbers are gone, with the fuzzy and anchor goldens replaced.
    Open: the shell heartbeat, which waits for Extras' ToolContext hold.
  timestamp: 2026-12-09T16:47:01.453171+00:00
- actor: wballard
  id: 01m9e6pg6e5qwfpbkw9m12ywcz
  text: All decided numbers are done (f671fb42, f8849fa1, b41db0c8). The last, the shell heartbeat, is its own card ^akyxyf8 (lane running on Extras 3ab2b23).
  timestamp: 2026-12-09T20:07:42.542933+00:00
position_column: done
position_ordinal: ffffffffff9580
title: 'Numbers that no card had: heartbeat, coalesce, watchdog poll, fuzzy thresholds and others'
---
Coordinator Q9 (2026-12-09): each number belongs to its owner, and each gets an event, a named source, or goes. From section 4 of /tmp/sah-shared/multitool-no-source-numbers-design.md:
- `Execute.heartbeatInterval` 30 s (a delay);
- `MCPServer+LiveCatalog` coalesce window 50 ms (a delay);
- `JSCInterpreter.watchdogPollInterval` 20 ms (a delay);
- `EditMatch` fuzzy thresholds 0.85 and 0.10 (their only source is Rust; they refuse matches);
- `EditEngine.contextRadius` 2;
- `BraveHTMLProvider.shortParagraphLength` 20;
- `FallbackParserPlugin.chunkLineCount` 20 (its only source is Rust);
- the `LibGit2MergeTarget` weights.
For each one, a test shows the behavior after the change.
#no-made-up-limits