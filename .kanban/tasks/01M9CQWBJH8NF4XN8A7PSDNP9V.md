---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffff8680
title: verbs(of:) builds a tool's descriptors and name table one time, not once per verb
---
Measured by Kanban's helper for ACPAgent: about 0.45 s of processor time in each `session/new` comes from `RegistrySource.verbs(of:)` (Surface/RegistrySource.swift:489).
- Each `OperationVerbTool.init` calls `modelName(of:in:)` (OperationVerbTool.swift:108), which rebuilds ALL the parent's descriptors and their alias lookups (Extras OperationTool.swift:604, NounAliasTable.swift:142).
- So N verbs make N² descriptors.
Fix: in `verbs(of:)`, read the parent's `modelOperationDescriptors` and build its short-name table (`ModelOperationName.of`) ONE time for the tool, then pass the descriptor and its model name to each `OperationVerbTool`. This happens one time for each build of the surface: no cache across sessions or builds.
- [ ] Measure first. Extras 7d2b9ff stores `operationDescriptors` at init, so check how much is left with the new pin, and say it.
- [ ] Test: the count of descriptor and name-table builds for one tool of N verbs is 1, not N (a counting seam, no clock).
- [ ] The verbs, names, `tools.*` paths and index entries are unchanged, so the goldens stay the same.
#perf #surface