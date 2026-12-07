---
assignees:
- claude-code
position_column: todo
position_ordinal: a580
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