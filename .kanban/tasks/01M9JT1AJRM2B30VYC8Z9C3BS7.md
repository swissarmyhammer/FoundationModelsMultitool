---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n34hy9k5ba2t93rr9bf2b4
  text: 'Skipped by the coordinator (user scope change 2026-12-12): no path rules or path mechanisms; TouchedPaths is going away in a removal lane. No change made for this card in lane-smallsec.'
  timestamp: 2026-12-12T12:20:09.801610+00:00
- actor: claude-code
  id: 01m9n35c366wnsj6pcdkdssdx0
  text: 'Closed (2026-12-12), OBSOLETE: TouchedPaths (the path declaration for folder rules) goes with the folder rules, by the user''s decision (no folder rules; the OS protects files). See card 0kth8ya.'
  timestamp: 2026-12-12T12:20:36.582723+00:00
position_column: done
position_ordinal: fffffffffffe80
title: 'TouchedPaths: the reprinted file document can pass the size limits that the original passed; stale doc comment'
---
From the review of eab85495 (2026-12-11), reasoned from code, not reproduced. Capabilities/Files/TouchedPaths.swift:225-238 and :158: `select` applies the 15,000-token and 1 MiB limits to the REPRINTED pruned document, which can be larger than the original (an anonymous shorthand gains `query`; tabs print as \t; block strings gain indentation). A valid file call at the limit gets PATHS_NOT_CHECKED. It fails closed. :121: the doc comment says there is no walk of its own over the fragments; fileDocument and spreadFragments now walk them.

- [ ] Red test at the token limit with an anonymous shorthand; the limits apply to the caller's text only.
- [ ] The comment says what the code does.

#files