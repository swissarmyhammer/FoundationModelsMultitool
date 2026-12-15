---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb580
title: 'graphql: item fields selected on a page go into items { … }, with a warning'
---
`status { files { path status } }` gave 'GitStatusFilePage has no field "path". The fields of GitStatusFilePage are: items, nextCursor, total.' (bench default24b, django-14580/14608/14667).

Fix (forgiving, every paged field of every group): `PageItems` walks the admitted document with the composed schema; a selection on a type with an `items` list whose fields are all fields of the item type and none of the page type (no fragments) is wrapped in `items { … }`, with warning PAGE_ITEMS_ADDED naming each page. Runs before the alias and missing-selection rewrites.

Tests: ComposedGraphQLDelegationTests "Item fields on a page". #bug