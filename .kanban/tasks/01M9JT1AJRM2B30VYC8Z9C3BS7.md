---
assignees:
- claude-code
position_column: todo
position_ordinal: ff8980
title: 'TouchedPaths: the reprinted file document can pass the size limits that the original passed; stale doc comment'
---
From the review of eab85495 (2026-12-11), reasoned from code, not reproduced. Capabilities/Files/TouchedPaths.swift:225-238 and :158: `select` applies the 15,000-token and 1 MiB limits to the REPRINTED pruned document, which can be larger than the original (an anonymous shorthand gains `query`; tabs print as \t; block strings gain indentation). A valid file call at the limit gets PATHS_NOT_CHECKED. It fails closed. :121: the doc comment says there is no walk of its own over the fragments; fileDocument and spreadFragments now walk them.

- [ ] Red test at the token limit with an anonymous shorthand; the limits apply to the caller's text only.
- [ ] The comment says what the code does.

#files