---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bnjd6qeev7fmfqwvdskgn8
  text: |-
    HELP CARD (self-contained). Branch `help/01M9BFS8`, from origin/main (M5 is there).
    Files: Sources/FoundationModelsMultitool/Discovery/UnknownToolHint.swift and Tests/FoundationModelsMultitoolTests/UnknownToolHint*Tests.swift.
    Acceptance:
    - An unmounted tool name gets the general answer that names `searchTools` (when discovery is mounted) and `graphql`.
    - An old noun or tool name gets the SAME general answer, with no table of old names.
    - In direct mode the answer does not name `searchTools`.
    - No other file changes.
  timestamp: 2026-12-08T20:29:53.751246+00:00
position_column: done
position_ordinal: fffffffff380
title: 'UnknownToolHint: general answer for a name that is not mounted'
---
From the half's M5 row, ACCEPTED by the coordinator with one limit. When the model calls a tool name that is not mounted, the answer is the GENERAL hint: "no tool of that name; search the tools, or use `graphql`". There is NO table of old names: the no-backward-compatibility rule applies, so there is no alias and no message for an old name.

- Where: `UnknownToolHint` (the unknown-tool corrective of the session mount).
- The text names `searchTools` when discovery is mounted, and `graphql` always (it is mounted in both modes since M5, 15960952).
- Tests: an unknown name gives the general hint; an old noun name gives the same general hint (no special case); direct mode's hint does not name `searchTools`.
#graphql