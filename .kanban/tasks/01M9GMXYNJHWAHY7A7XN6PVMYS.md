---
comments:
- actor: claude-code
  id: 01m9gsjz23393gyhvdwttcsaba
  text: |-
    ### implement — changed
    - evidence: main 3bd23674 (full run ss-full2: 5426 passed, 1 known issue); review REVISE with 2 doc findings, both fixed
    - sessions is a section of the root search (a server group, so no SESSION_REQUIRED); SessionSearchConnection.rows: [SearchRow!]!; SearchRow.snippet has the read session mark; the Trash corrective uses the graphql form
    - a host that mounts sessions with no searcher gets a session section with MISSING_SEARCHER
  timestamp: 2026-12-10T20:16:18.499131+00:00
position_column: done
position_ordinal: ffffffffffcc80
title: 'sessions joins the unified search: its search page gives SearchRow rows; the Trash corrective uses the graphql form'
---
From the unified search lane (e240420c): SessionSearchConnection has no Extras SearchRow rows, so sessions is not a section of sah's root search. Give the sessions search page the shared rows (id, noun, title, snippet, matchedKeys) beside items; test it is a section in name order. Also the root search's Trash refusal uses Trash.searchCorrective(nouns:); use searchCorrective(group:). #graphql #sessions #search