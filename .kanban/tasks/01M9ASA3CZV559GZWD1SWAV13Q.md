---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b0ng2mrzc903ffrpvz54jr
  text: |-
    Extras piece (3) is on main at 0766bef (2026-12-08): `OperationExposure { graphQL, tool, both }`.
    - `@Operation(…, exposure:)`. An operation that states none is `.both`, with `statesExposure` false.
    - `OperationDescriptor.exposure` and `statesExposure`.
    - `operationDescriptors` stays the FULL list. `modelOperationDescriptors` and `fieldOperationDescriptors` are the views, and `OperationTool.modelOperations` is the model view of the tool.
    - `call(arguments:)`, the op schema and the command line read the model view. `perform(_:)` (the host path that a GraphQL resolver calls) reads the full list.
    - A model call to a `.graphQL` op gives: "The operation `trash skill` is in GraphQL only, in the group `skills`. Use the `graphql` tool."
    So `RegistrySource.verbs(of:)` and the searchTools index read `modelOperationDescriptors`.
  timestamp: 2026-12-08T14:24:34.900638+00:00
position_column: done
position_ordinal: ffffffffdb80
title: 'M1: OperationDescriptor.exposure decides the verbs, tools.* and the searchTools index'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q (the tool surface of 2026-12-08). Design: Extras docs/SHARED-SURFACES.md "The unified namespace" (035050d, bce3c6a), part 1, part 2, part 9.2.
DEPENDS ON: Extras step 1 piece (3), `exposure` and the two views. Its id comes from foundationmodelsextras-4c.
- [ ] `RegistrySource.verbs(of:)` (RegistrySource.swift:466-471) mounts only the model view (`.tool`/`.both`) as `OperationVerbTool`, so `tools.<noun>.<verb>` and the searchTools index (Q7 option B: the model view, the MCP server tools and the app tools, not the groups) follow the mark.
- [ ] `operationDescriptors` stays the full list. The field view is unchanged.
- [ ] An operation with no mark keeps both surfaces during the move, with the Extras diagnostic.
- [ ] Tests: one for each mount path, showing that a `.graphQL` operation is not in `tools.*` or the index, and that a `.tool` operation is in both.
Build BESIDE today's surface: remove nothing (step 5 removes). #tool-consistency #unified-namespace