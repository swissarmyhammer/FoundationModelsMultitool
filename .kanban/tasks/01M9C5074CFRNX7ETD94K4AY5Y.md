---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9carm8wkt9z181fy1332tnh
  text: |-
    HELP CARD for agentviewkit-0b (1 of 3, in this order). Branch `help/4k4ay5y`.
    Files: Capabilities/Files/GlobEngine.swift, GlobPageHeap.swift, FileWalker.swift, and the glob tests.
    Acceptance:
    - find when two matches can have the same page id (the additional roots, a symlink);
    - make the id unique, or remove the duplicate at the walk;
    - a test: two such matches across a page boundary are both given, one time each;
    - the seeded reference test still passes.
  timestamp: 2026-12-09T02:40:17.692019+00:00
position_column: done
position_ordinal: fffffffffe80
title: A glob cursor skips a match that shares its time and path with the match before it
---
Found by the bounded-walk lane (main 34a70d36). The same fault is in the old full-sort code.
The fault: two matches with the SAME modification time and the SAME path, for example the same relative path under two search roots, or a repeated listing. When a page boundary falls between them, the strict `(value, id)` compare of the cursor skips the second one, so a model that pages through the matches never sees it.
- [ ] Find when two matches can have the same id (for example the additional roots, or a symlink shown twice) and decide: make the page id unique (for example the absolute path, or the root plus the path), or remove the duplicate at the walk.
- [ ] Test: two matches with the same time and path across a page boundary are both given, one time each.
#files #bug