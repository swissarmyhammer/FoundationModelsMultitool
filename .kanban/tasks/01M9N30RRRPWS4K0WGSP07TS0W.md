---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nfbb87emx2j43w8dbvt3t7
  text: 'Research: Hashline.swift (573 lines) held the anchors (tag/parse/resolve/blocks, CRC hash) and also the line model (splitLines) and wholeFileHash. Anchors removed; splitLines and wholeFileHash move to FileLines.swift. proximityWindow no longer exists in the tree (closed earlier by 442p8ys, zero hits). No files SKILL.md in this tree (only sessions, mcp-servers; no anchor text). Edit by line range does not exist, so nothing to keep there. ACPAgent asks format "plain" and sends no anchors (one stale comment in PromptContent.swift). TestudoApp does not use files read/edit anchors.'
  timestamp: 2026-12-12T15:53:35.239359+00:00
- actor: claude-code
  id: 01m9nfqv655gnp4xjr2bqdtvqe
  text: |-
    ### implement — changed
    - evidence: lane-anchors commit; full run `/tmp/sah-build-remote swift test --force-resolved-versions` 5072 tests / 395 suites passed (1 known issue, pre-existing). First run had 8 issues from ForgivingBindings `tag` regex still stripping `N:HH|`; fixed to `N: `. 43 files, +498 / -2370.
    - next: review
  timestamp: 2026-12-12T16:00:24.773923+00:00
position_column: done
position_ordinal: ffffffffffff9380
title: 'files: remove the line anchors (N:HH| hashes) from tools.files.read and edit; line numbers and find/replace stay'
---
The user's decision (2026-12-12): "we should have long since eliminated the line anchors -- line numbers, find/replace are OK but line anchors are not useful to either read or write". Also answers 4kghy8r: no anchors on the GraphQL File.
- [ ] `read file` gives lines with numbers only (no hash anchor); `edit file` takes find/replace (exact text, with its existing rungs) and line numbers where it has them, no anchor form; remove Hashline anchors (Hashline.swift), the anchor rung of the edit match, the `proximityWindow`, the anchor parameter texts, the near-miss output that shows anchors.
- [ ] Remove from docs (docs/GUIDE.md, SECURITY.md), the descriptions, the goldens, the tests, and any skill text that teaches anchors (the skills owner is told through the gj07wzk message).
- [ ] The edit near-misses and the hidden-content rules (EditContentReadRuleTests) still hold without anchors.
- [ ] Break and fix; no alias for the old form. State the break for ACPAgent and TestudoApp if either uses anchors. Card 442p8ys row 8 (proximityWindow) is closed by this.
#files #break