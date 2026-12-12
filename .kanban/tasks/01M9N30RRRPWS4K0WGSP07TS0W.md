---
assignees:
- claude-code
position_column: todo
position_ordinal: ff8d80
title: 'files: remove the line anchors (N:HH| hashes) from tools.files.read and edit; line numbers and find/replace stay'
---
The user's decision (2026-12-12): "we should have long since eliminated the line anchors -- line numbers, find/replace are OK but line anchors are not useful to either read or write". Also answers 4kghy8r: no anchors on the GraphQL File.
- [ ] `read file` gives lines with numbers only (no hash anchor); `edit file` takes find/replace (exact text, with its existing rungs) and line numbers where it has them, no anchor form; remove Hashline anchors (Hashline.swift), the anchor rung of the edit match, the `proximityWindow`, the anchor parameter texts, the near-miss output that shows anchors.
- [ ] Remove from docs (docs/GUIDE.md, SECURITY.md), the descriptions, the goldens, the tests, and any skill text that teaches anchors (the skills owner is told through the gj07wzk message).
- [ ] The edit near-misses and the hidden-content rules (EditContentReadRuleTests) still hold without anchors.
- [ ] Break and fix; no alias for the old form. State the break for ACPAgent and TestudoApp if either uses anchors. Card 442p8ys row 8 (proximityWindow) is closed by this.
#files #break