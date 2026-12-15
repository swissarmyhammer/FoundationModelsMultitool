---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffaf80
title: 'graphql: a field of an object type selected as a leaf gets the leaf fields of its type, with a warning'
---
`{ kanban { show(id: "x") { title column } } }` (column: Column!) and `{ git { status } }` (GitStatus!) gave GRAPHQL_VALIDATION_FAILED "must have a selection of subfields" with no correction and no field list (bench default24b, django-13447 and django-13710).

Fix (forgiving): `MissingSelections` walks the admitted document with the composed schema; each field of an object/interface/union type with no selection set gets ` { <scalar/enum fields with no required args, not deprecated> }` (or `__typename`) after its arguments and directives, and extensions.warnings gets SELECTION_ADDED naming each path and its fields. GraphQLSwift's Field location ends at the name (the parser takes it before the arguments), so the end comes from a scan of the text.

Tests: ComposedGraphQLDelegationTests "An object field with no selection", UnifiedGraphQLToolTests. #bug