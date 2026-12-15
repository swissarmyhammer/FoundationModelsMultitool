---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb980
title: 'graphql: an enum value as a quoted string or in another case runs as the value of its enum'
---
`kind: "method"` gave 'Enum "SymbolKind" cannot represent non-enum value: "method"' (bench default24b).

Fix (general): `EnumValueMatch` walks each argument value with its input type (`ArgumentValueWalk`: field arguments, list items, input object fields); a string or enum value in an enum position that matches exactly one value of the enum with case, `_` and `-` ignored is written as that value, with warning ENUM_VALUE_MATCHED. No match, or two, stays an error.

Tests: ComposedGraphQLDelegationTests "Enum values and ID variables" (fixture AddNoteInput gets kind: NoteKind). #bug