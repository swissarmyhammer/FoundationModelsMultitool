---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffbd80
title: 'graphql: show(path:) runs as show(id:), items on a type that is no page goes into its page field, and an empty { } is filled'
---
Bench default24b django-14855: 'FilesQuery.show has no argument "path"', 'GitChanges has no field "items"', and 'Expected Name, found }' for `{ git { status { } } }`.

Fix (general):
- `IDArgument`: a field with an `id` argument that the call leaves out, and one of path/file/filePath/ref/sha it lacks, gets `id` (ID_ARGUMENT_MATCHED). The rename code is shared with PageSizeArgument (`ArgumentRename`).
- `PageFieldItems`: `items { ... }` on a type with no `items` field and exactly one page field that needs no argument goes inside that field (PAGE_FIELD_ADDED).
- `UnclosedBrackets`: the hint names each empty selection set `{ }` by line and column ("a selection set needs at least one field"); the candidate removes it (not an empty input object inside `(` or `[`) so MissingSelections fills the field (EMPTY_SELECTION_REMOVED).

Tests: ComposedGraphQLDelegationTests, UnclosedBracketsTests, UnifiedGraphQLToolTests. #bug