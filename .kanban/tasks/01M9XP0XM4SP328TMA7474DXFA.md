---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffbb80
title: 'graphql: a page-size argument by another name runs as the page-size argument of its field'
---
`files { search(limit: ...) }` gave 'has no argument "limit"' (bench default24b, django-14752 and django-14787).

Fix (general): `PageSizeArgument` (on `ArgumentValueWalk.walkFields`). When a field has exactly one Int argument named a page-size word (first, limit, top, max, count, pageSize, n, size, take; any case), the call does not give it, and the call gives exactly one other page-size word the field lacks, that argument is renamed, with warning PAGE_SIZE_ARGUMENT_MATCHED. `last` is not mapped: no field pages from the end, and its validation correction already lists the field's arguments.

Tests: ComposedGraphQLDelegationTests "Page-size arguments by another name". #bug