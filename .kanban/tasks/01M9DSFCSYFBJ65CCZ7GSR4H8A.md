---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9g069jahjh89ynjsd3nzqg8
  text: Done on main 1902f54c (full run 5331 tests; review PASS). A chunk is a paragraph of non-blank lines; blank lines are in no chunk; its name is its trimmed first line (a repeat gets ' (2)'); its hash is its content. A new paragraph is one added. Goldens worked out by hand. No name length limit (no named source).
  timestamp: 2026-12-10T12:52:28.874409+00:00
position_column: done
position_ordinal: ffffffffffb780
title: A text-file diff names a paragraph by its content, so a new paragraph does not rename its neighbour
---
From the paragraph-chunk lane (main 8849fa1 range). The fallback plugin names a chunk by its line span (`lines 4-6`), and the blank lines after a paragraph belong to it. So adding or deleting a paragraph also reports the paragraph before it as `renamed`, because its span and its trailing blank line change. The goldens record this.
- [ ] Name and hash a paragraph so that its own text decides its id and hash (for example the trailing blank lines are not part of the hash), so that adding a paragraph gives only one `added`.
- [ ] The four text goldens change; work them out from the rule by hand.
Priority: low (a diff shows one extra entity).
#git