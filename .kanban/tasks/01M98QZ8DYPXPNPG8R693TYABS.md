---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99etbjg794srx311kfeesnh
  text: |-
    ### Lane E: the pages AND the filter of Query.files in one lane (coordinator, 2026-12-07)
    - The filter is a part of the page identity, so the pages and `filter` of `Query.files` and of `list files` go together in lane E.
    - The file item becomes a `SearchableMetadata` with exactly the keys `name`, `path`, `kind` (file/folder), `ext`, `modified`; the tool text states them.
    - Use `ListPaging` / `PageList` with the filter in the list parts; the shared pieces (a coded INVALID_QUERY, a list-filter helper of the registry, a public filter part format and `PageRequest.after(in:)` of Extras) come; until then each own piece is ONE function, so the change is one line.
  timestamp: 2026-12-07T23:53:25.328271+00:00
- actor: claude-code
  id: 01m9n24k8c6vcskd83wgnqryq3
  text: 'Closed by the sweep (2026-12-12), DONE: Query.files(first: Int = 10, after) gives a FilePage { items nextCursor } (Goldens/files.graphql:490-500; FilesGraphTreePageTests "a page size below 1 gives INVALID_PAGE_SIZE"); list files takes limit and cursor (FilesToolOperations.swift:401-405); the glob cap of 10000 is gone.'
  timestamp: 2026-12-12T12:02:42.572553+00:00
position_column: done
position_ordinal: fffffffffff680
title: The list of files gives pages of 10 with a cursor
---
## Why
The catalog contract (each list and search pages in one way: `limit` and `cursor` in the tool, `first` and `after` in the endpoint, a `<Noun>Page` with `items` and `nextCursor`, default 10, no maximum). The page check of Extras dec6769 gives these problems for the noun `file` (FilesConformanceTests, a known issue until this card):
- The field Query.files has no argument first.
- The field Query.files has no argument after.
- The field Query.files does not give a non-null FilePage.
- The operation list files has no parameter limit.
- The operation list files has no parameter cursor.

## Work
- [ ] `list files` takes `limit` (alias `first`, default `ListPaging.defaultSize`, no maximum, `INVALID_PAGE_SIZE` below 1) and `cursor` (alias `after`); `Query.files(first:after:)` gives `FilePage { items nextCursor }` with the cursor form of Extras.
- [ ] The glob cap of 10000 and the grep and list caps go (no number with no source); see the open work "the files pages" of the handoff 01M98GBE30SVEX8JPN3EEAEH7Q.
- [ ] The known issue in FilesConformanceTests goes away.
- [ ] Callers on origin/main of TestudoApp and ACPAgent that read `Query.files`: the lines to the coordinator.