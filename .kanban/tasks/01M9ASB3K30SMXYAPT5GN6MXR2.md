---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9asm40mc9g24d18nassw8ep
  text: |-
    Decisions (2026-12-08, the lane's recommendations, taken under the 15-minute rule):
    - Q1: a marks table. `now` allows outside clients. `variables` and `os` refuse outside clients with `EXTERNAL_CLIENT_NOT_ALLOWED` (API keys, user name, home, host). The model and the user's own devices see what the tool verb gives today, with no redaction (user decision 2026-10-08).
    - Q2: a standalone public `EnvironmentGraph`, attached to nothing until step 3, so no ACPAgent or TestudoApp break.
    - Q3: coded errors (`UNKNOWN_TIME_ZONE`, `NAME_AND_PREFIX`). A name that is not set gives an empty list.
    - No `GraphQLEndpointConformance`: there is no change feed. The SDL golden, the GraphQLTestKit description check and the behavior tests are enough.
  timestamp: 2026-12-08T12:21:29.748282+00:00
position_column: done
position_ordinal: ffffffffd580
title: 'The environment GraphQL group: now, os, variables (no tool)'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Coordinator: START NOW (2026-12-08); needs nothing from step 1. Environment is GraphQL only.
- [ ] A small environment endpoint (scope server) with query fields for now, os and variables, reusing the engines in Capabilities/Environment (OperatingSystem.swift and the others), not copies.
- [ ] Descriptions for each type and field, an SDL golden, the `GraphQLTestKit` description check, and tests.
- [ ] Variables: the same filter and the same secret handling as the tool verb today. Find it and reuse it.
- [ ] No tool operation is added. The environment tool verbs stay until step 5.
- [ ] Later (step 3): it gives its `GraphQLCatalogGroup`. #unified-namespace