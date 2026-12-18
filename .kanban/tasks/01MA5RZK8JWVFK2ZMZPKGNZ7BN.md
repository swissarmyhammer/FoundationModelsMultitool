---
depends_on:
- 01MA5RZJ1N9RNVW9P41ERJ3P07
position_column: todo
position_ordinal: '8380'
title: One source for aliases, enum matching and op keys (D11-D14)
---
From audit ^4zxajyy. Fix with TDD. No special cases: merge the paths (one shared path, other routes call it). Runtime structures: no nil-with-meaning; resolve config at the edge into enums with associated values.

## Items (from ^4zxajyy, verbatim)

- [ ] **D11. The argument aliases of one verb come from two sources: the descriptor and `AliasTableOwning.aliasTables`.**
  - Source 1: `OperationVerbTool.declaredArgumentAliases` (Surface/OperationVerbTool.swift:413-416) reads `descriptor.parameters[].aliases`. Extras fills these from `resolver.acceptedAliases`.
  - Source 2: `OperationVerbTool.aliasTable` (:398-404) reads `AliasTableOwning`, with conformances at ShellTool.swift:217, SessionNames.swift:290 and MCPServerNames.swift:54. Each lists again the tables it already gives `OperationResolver(nouns:)` (ShellTool.swift:112, SessionsTool.swift:181, MCPServersTool.swift:120). `ArgumentSpellings.renames` (Invocation/ArgumentSpellings.swift:72-76) merges the two sources again.
  - Differences: The fallback uses its own `hasSameWordsInEitherNumber` lookup and skips the shared tables. Files, Web and Snapshots do not conform and get the same result from the descriptor alone.
  - Fix: `OperationVerbTool` builds `ParameterSpellings` from `descriptor.parameters` only, as `FilesTool.spellings(of:)` does. Delete `AliasTableOwning` and its three conformances.
- [ ] **D12. An enum value is matched forgivingly two ways: `ToolInvoker` and GraphQL `EnumValueMatch`.**
  - Implementation 1: `ToolInvoker.mappingEnumValueSynonyms` (Invocation/ToolInvoker.swift:625-685). It ignores letter case, reads a synonym table (`class`→`type`, `fn`→`function` …), takes the first match, and adds a note.
  - Implementation 2: `EnumValueMatch` (GraphQLComposition/EnumValueMatch.swift:40-89). It ignores letter case, `_` and `-`, needs a unique match, has no synonyms, and warns with `ENUM_VALUE_MATCHED`.
  - Differences: `kind:"class"` works only in a snippet. `get_symbol` matches only in GraphQL. With two candidates, one takes the first and the other refuses.
  - Fix: One `EnumValueMatch.match(_:among:)`. It uses `OperationKeys.normalized`, needs a unique match, and reads the shared synonym table. The ToolInvoker step and the GraphQL walk both call it.
- [ ] **D13. GraphQL argument-name aliases are a word list of their own, apart from the noun alias tables.**
  - Tables: Extras `NounAliasTable.Search.parameterAliases` (`query` ← text, q; `limit` ← first), `FileNames.patternAliases` (Files/FileNames.swift:158), and `SharedArgumentNames.table` (Invocation/SharedArgumentNames.swift:24-30).
  - GraphQL: `pageSizeWords` (GraphQLComposition/PageSizeArgument.swift:22) and `searchWords` (SearchArgument.swift:21), applied by `ArgumentRename.renamed` (PageSizeArgument.swift:74-100).
  - Differences: `top`/`take`/`max` rename only in GraphQL; `regex`/`expression` rename only on the tool. GraphQL ignores letter case only, not `OperationKeys.normalized`.
  - Fix: Put the page-size and search words in the Extras alias tables, and have `ArgumentRename` read each field's aliases from them (`NounAliasTable+FieldAliases`).
- [ ] **D14. The "op key" normalization is written six times.**
  - The shared one: Extras `OperationKeys.normalized` (lowercase, no `_` or `-`).
  - The copies:
    - `RootToolGroup.opKey` (MultiTool+RootToolGroups.swift:42-44) and the JS `opKey` (:116) also remove whitespace.
    - `SessionsPayloadReader.words(of:)` (SessionsPayloadReader.swift:177-179) also removes whitespace.
    - `EnumValueMatch.normalized` (EnumValueMatch.swift:86-88) is a verbatim copy.
    - The JS `norm` (MultiTool+ForgivingBindings.swift:328) is a copy.
    - `OperationVerbTool.opKey = "op"` (OperationVerbTool.swift:51) duplicates `OperationKeys.opFieldName`.
  - Differences: Whitespace counts in some copies and not in others.
  - Fix: Add `OperationKeys.normalizedOp` (whitespace-insensitive) in Extras and use it in place of the Swift copies. Use `OperationKeys.normalized` in `EnumValueMatch` and `opFieldName` in `OperationVerbTool`. Emit the JS helper from one Swift string. Many of these copies go away with D5 and D12.