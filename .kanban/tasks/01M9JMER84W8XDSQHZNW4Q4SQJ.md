---
assignees:
- claude-code
position_column: todo
position_ordinal: ff8780
title: Move FoundationModelsExtras to 2c23d20 or later, then remove GraphQLDefinitionNameCheck
---
At pin aa2d5996 the validation of GraphQL 4.4.0 ends the process on equal definitions (ten times `query M { a }`). `GraphQLDefinitionNameCheck` (card b3ak3h2) closes this for the doors of this package. It cannot close it where Extras runs `validate` first: a host's own `GraphQLTool` mounted on the session, or a host's `GraphQLGate.check`, over an endpoint of this package (the files GraphQLTool probe on origin/main 33af7a70 crashed). Extras 2c23d20 refuses such a document in `GraphQLCallerDocument`.

- [ ] Take Extras 2c23d20 or later.
- [ ] Show with the tests of GraphQLGateBypassTests that the doors still refuse, then remove `GraphQLDefinitionNameCheck`. #security #graphql