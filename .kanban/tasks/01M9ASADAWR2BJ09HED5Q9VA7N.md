---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9az08hhpssqsk49x8c1s87y
  text: |-
    Extras b801a92 (2026-12-08, from the Marketplaces pilot):
    - `GraphQLCatalogGroup.with(endpoint:)`: for a `sessionFolder` group, the HOST completes the group with its own session→endpoint map. The package's resolver gives its one endpoint only.
    - `Standard.cursor`: `cursor` is a standard query of each group. The composer delegates it like the other standard fields.
    - `Standard.changes`: names the package feed that `<group>Changed` delegates to.
  timestamp: 2026-12-08T13:55:30.481212+00:00
- actor: claude-code
  id: 01m9b473re3s29r69jypf1pj4f
  text: 'Extras (2026-12-08): `AsyncThrowingStream.single(_:)` and `encoding(_:with:)` of GraphQLRun.swift become public, in the same Extras step as `OperationDescribing.hasModelOperations` (^jseqfnk); one id comes for both. When it lands, the composer''s two helpers (`oneResponse`, `mapping`) go, and the composer uses the Extras functions. Extras decodes no `GraphQLError` from JSON, so the `IndexPath` decode bug touches only our composer, which reads package errors from the raw JSON.'
  timestamp: 2026-12-08T15:26:37.838637+00:00
- actor: claude-code
  id: 01m9b5c13j5gasjnz0yzvxygxf
  text: 'step: implement, outcome: changed (2026-12-08). Commits f21d2875 (compose one schema from static SDL; the doctor''s path), 98b594ad (delegation; error paths; feeds; no Task.detached), f29203a5 (group field aliases in the name rules; AMBIGUOUS_NAME), 972cbd4f (warnings prefixed "In the group `x`: "; other extension keys under extensions.groups.<group>.<key>; helper notes). Main merged as d99c7903. 77/77 filtered tests. Extras pin 5779b00 in this tree. Full run and an independent review are in progress.'
  timestamp: 2026-12-08T15:46:47.538954+00:00
depends_on:
- 01M9ASA7C9ZM7THXH989XVKF42
position_column: done
position_ordinal: ffffffffdc80
title: 'M3: the composer of the one schema: type merge, delegation, error paths, feeds'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Design: Extras SHARED-SURFACES part 5 and part 7; our half section 2. CRITICAL LANE: build with /tmp/sah-build-first.
DEPENDS ON: M2; Extras step 1 piece (1).
- [ ] Parse each group's static SDL. Make one GraphQLSchema with root Query, Mutation and Subscription, one field for each group (`skills: SkillsQuery!`, `skills: SkillsMutation!`), with the group types from the standard map and the extra fields.
- [ ] Type merge: equal definitions merge (descriptions are not compared). A different definition is refused with `GraphQLCompositionError.typeClash(type:groups:)`. No prefix.
- [ ] Delegation: the resolver of a group root field rewrites its selection into ONE package document (`list(...)` becomes `list: skills(...)`, with the aliases, the variables that it reads, and the fragments moved onto the package root type), runs it on the package endpoint with the viewer of the call, and gives back `data`.
- [ ] Each package document gets ONLY the variables that it reads.
- [ ] Error paths are moved under the group (`["trashSkill"]` becomes `["skills","trash"]`). `extensions.code` stays. `extensions.warnings` and `extensions.rewrites` are merged, with the group.
- [ ] Feeds: `<group>Changed(after:)` delegates to the package `changes(after:)`. Extra feeds are `<group><Feed>`.
- [ ] Introspection runs on the composed schema.
- [ ] Tests: order of mutation writes, a clash, fragments, variables, error paths, a feed. #unified-namespace