---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffa280
title: 'Building an OperationTool does not scale with threads (Extras): 30 concurrent SessionsTool(directory:) builds take 0.33 s, 18x one'
---
Found while fixing ^136bx1a (2026-12-12). After the GraphQL composition cache, the remaining build cost that does not scale is `OperationTool.init` in FoundationModelsExtras, reached from `SessionsTool.makeOperationTool`: one `SessionsTool(directory:)` takes 18 ms alone; 30 concurrent take 330 ms wall and 9.5 s cpu (about 18 times one; 100 concurrent took 1.16 s). A `sample` of the test process (m3u1, debug) shows `OperationDescriptor.init` -> `OperationResolver.acceptedAliases(of:among:ofNoun:forVerb:)` -> `ArgumentRenames` -> `NounAliasTable.table(ofNoun:among:)` -> `NameMatcher.hasSameWordsInEitherNumber` -> `NameWords.init(splitting:)` for each operation and each alias (the same pure word splits again for each build), and the Swift runtime generic metadata cache (`getCache`, `ConcurrentReadableHashMap.find`, `getGenericContext`) as the top of stack. Fix in Extras: cache the pure results (the name words of a noun table / the alias table of an operation set), or avoid the repeated generic work; then check the full suite's Sessions* suites, which still take 55-62 s in the parallel run (the whole run: 69 s, 5131 tests).

- [ ] Cache the repeated pure work of `OperationTool.init` (name words, alias tables) in Extras.
- [ ] 30 concurrent `SessionsTool(directory:)` builds take no more than 3 times one.

#performance #ci