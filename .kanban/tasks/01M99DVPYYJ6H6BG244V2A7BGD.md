---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99mv3kkthmcrktj1w2v4qad
  text: |-
    ### done (2026-12-07)
    - main 01a24f9d594325a9cd607aa3fa4d2cb922f161c5 (04afdb45 + 01a24f9d). Full run 4127 green, 4 known issues.
    - Removed public API: `SessionSearchResult.score` and `init(session:score:hitCount:hits:)` → `init(session:hitCount:hits:)`; `ExternalSessionSearchResult.score` and `init(session:score:field:)` → `init(session:field:)`; the endpoint fields `SessionSearchResult.score` and `ExternalSessionSearchResult.score` (golden sessions.graphql). The internal `SessionSearchMatch.score` too.
    - The contract: the place of a result in its GROUP (the preferred folder first, then the others) is its rank; a query with no ranking text gives each group in date order, newest first; the same request gives the same order.
    - Review by hand of 04afdb45: merge, 6 MINOR (docs and one test code), all corrected in 01a24f9d. No finding is open.
    - ACPAgent pins this id (its lane F removes the score on its side); the registry's removal of its old search was waiting on it.
  timestamp: 2026-12-08T01:38:41.395627+00:00
position_column: done
position_ordinal: ffffffffcf80
title: 'A session search gives an order and no score: SessionSearchMatch.score and ExternalSessionSearchResult.score go'
---
From the registry through the coordinator (2026-12-07). The removal of the old search of the registry (branch `search-7-remove-old-search`, 92448b7) waits on this. The new search gives an order and no score; the catalog contract says that only a search ranks, and it gives no score. Decision: drop both fields; the place in the result is the rank.

Multitool:
- `SessionTranscriptSearcher.swift:277` and `:305`: `score` of `ExternalSessionSearchResult` and `SessionSearchMatch` and their `init(... score:)` go (public API).
- `SessionsGraphSearch.swift:163`, `:176`, `:190`, `:201`: the endpoint field `score` goes (goldens).
- `SessionsToolSearchOperation.swift:29`: the tool answer shows no score.

ACPAgent reads the fields (it must change in the same move; on a branch until then):
- `Search/TranscriptSearchIndex+Search.swift:172` and `:338`, `Search/TranscriptSearchIndex+External.swift:78`: init with `score:`.
- `Search/TranscriptSearchCandidate.swift:28`, `Search/TranscriptIndexSearchPage.swift:30`, `Search/TranscriptSearchSessionCollector.swift:35`: its own order uses the score; it must give the matches in rank order instead.

- [ ] Multitool branch `search-no-score`: the fields go, the order of the array is the rank, tests and goldens.
- [ ] The lines to ACPAgent; push to main when ACPAgent is ready (a red ACPAgent CI for a time is accepted). #sessions #search-consistency