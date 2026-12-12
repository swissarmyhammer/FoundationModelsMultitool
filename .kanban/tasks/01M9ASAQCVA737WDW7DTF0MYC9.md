---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ashqjvn82tdk9xyen44q33
  text: 'Promised to FoundationModelsAgents (decision D1, 2026-12-08): the `graphql` tool runs the document in the tool call''s task, so a package resolver sees `ToolContext.current` with the model''s session. Add a test: a resolver reads `ToolContext.current` through the direct `graphql` tool and through `tools.graphql` in a snippet, and gets the session. Use no `Task.detached` anywhere in the composer or the tool.'
  timestamp: 2026-12-08T12:20:11.483930+00:00
- actor: claude-code
  id: 01m9b3hm9t13m8kwzq5bzgqhq7
  text: 'Extras 5779b00 (^hqqag89, 2026-12-08): `GraphQLCatalogGroup.fieldAliases: [String: [String]]` (the init default is generated from `noun` when it is given), and `GraphQLCatalogGroup.standardFieldAliases(of:fields:)`. For the near-field match: build the `CanonicalName` of each group field as `CanonicalName(name: field, aliases: group.fieldAliases[field] ?? [])`, set `GraphQLNameRules.groups`, and match at `.groupField(of: .query/.mutation)`. Example for skills: trash ← remove, delete, rm, del; search ← find; add ← create, new; update ← edit, change; restore ← untrash, putBack; show ← get; list ← all. An exact field name always wins, and a shared alias gives a tie. (If the composer lane M3 already sets the name rules, M5 only adds the near-field error.)'
  timestamp: 2026-12-08T15:14:53.882817+00:00
depends_on:
- 01M9ASAKJT6C9PPQZWJZ64F24G
position_column: done
position_ordinal: ffffffffe280
title: 'M5: the `graphql` tool, `tools.graphql`, the generated map and near-field errors'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Design: Extras SHARED-SURFACES parts 2, 7, 8; our half section 6 and "The `graphql` tool for the model".
DEPENDS ON: M4; Extras step 1 pieces (4) `toolGuidance`/`mapLine` and (5) `NamePosition.groupField`.
- [ ] `UnifiedGraphQLTool`, name `graphql`, arguments `query`, `variables`, `operationName`. It runs `GraphQLTool.answer` on the `sah` endpoint of the session, with the subscription refusal, the session group set, the rule gate and the child-run test. Introspection stays on.
- [ ] Its description is GENERATED: the contract plus the `mapLine` of each mounted group, in group order, plus the introspection query for one group (`__type(name: "<Group>Query")`). It is computed only when the registry changes.
- [ ] `tools.graphql(query, variables?, operationName?)` in the runCode preamble, beside `tools.runCode` and `tools.searchTools` (MultiTool.swift:1503-1506). It passes `InnerCallCheck` with path `graphql`.
- [ ] A wrong field in a group gives a coded error that names the near fields (`NamePosition.groupField`).
- [ ] Mount order: searchTools, runCode, graphql, beside today's tools.
- [ ] Tests. #unified-namespace