---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffba80
title: 'graphql: a String variable in ID positions runs as ID, and the reverse'
---
'Variable "$task" of type "String!" used in position expecting ID!' (bench default24b, kanban).

Fix (general): `VariableIDType` reads the type that each position of a variable expects (`ArgumentValueWalk`); a variable declared String (or ID), with or without !, whose positions all expect the other of the two gets its declared name changed, with warning VARIABLE_TYPE_MATCHED. A variable used in both kinds of positions, or a list type, stays as it is.

Tests: ComposedGraphQLDelegationTests. #bug