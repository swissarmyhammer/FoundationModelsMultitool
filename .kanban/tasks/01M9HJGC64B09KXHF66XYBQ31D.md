---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9hny2qq6xf8r68xszfa4byv
  text: 'Done on main 16e0f9a4 (5679 passed, 1 known issue; reviewed; the post-review fixes read by the lead). unknownfacts-app ebb7a61a (5276; known state only) NOT reviewed yet: review requested. add share needs read session; a mutation selecting more than id needs the read of the object; an ambiguous reference gives count and ids. A host that gates a package endpoint itself (ACPAgent''s tunnel) gets neither.'
  timestamp: 2026-12-11T04:31:42.839137+00:00
position_column: done
position_ordinal: ffffffffffe080
title: 'SECURITY: a mutation''s selection meets the reads; add share needs read session; an ambiguous reference hides titles'
---
The coordinator's decisions after ^rcafsch ("content is covered through each door"). Starts after the crash limits (^pv9dcj6) are on the app branch.

- [ ] add share needs `read session` (its link gives the transcript).
- [ ] The selection of a mutation's return is checked like a query's selection: each content field of the returned Session meets its read; a denied read refuses the document BEFORE the mutation runs (a caller that may change and not read selects only id).
- [ ] An ambiguous session reference answers with the ids and the count; titles only when `show session` is allowed for those sessions.
- [ ] Red tests first. main and unknownfacts-app. #security #rules #sessions