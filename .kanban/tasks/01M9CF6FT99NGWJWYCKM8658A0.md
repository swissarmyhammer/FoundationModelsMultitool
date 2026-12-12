---
assignees:
- claude-code
position_column: done
position_ordinal: fffffffffd80
title: The files list resumes its walk at the cursor (no full walk for each page)
---
From TestudoApp and SnapshotViewKit (main 16d99eb3 and later). The files tree read (`files(filter: "under:.")`, and the `list files` op) walks the WHOLE tree again for each page. With the page standard (default 10, no maximum, every page by cursor), a tree of N items read by the app costs about N²/10 visits. The app will not send a larger `first`, because a size needs a named source.
- [ ] The cursor RESUMES the walk. The list order is a sorted path order, so the cursor holds the path of the last item, and the walk goes in that sorted order and skips each folder whose whole subtree sorts before the cursor. It does not visit them.
- [ ] The same items, order, `nextCursor`, `total` and page codes as today. If `total` needs a full walk, make it null where a count is costly (the page standard), and say so.
- [ ] Test: a counting lister. A multi-page read of a tree of N items visits each folder at most a bounded number of times (about N visits in all, not N²/10). Compare it with a reference over seeded random trees (no clock).
- [ ] The glob walk is a separate path (^j9rtmr6, done); do not change it.
#files #perf