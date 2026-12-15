---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb080
title: 'graphql: a mutation of query fields runs as a query; a mutation that mixes them is refused with a correction'
---
`mutation { kanban { show(...) {...} } }` gave 'KanbanMutation has no field "show"' though show is on the group's query type (bench default24b, django-13925).

Fix (forgiving): `QueryFieldsInMutation` runs first in the composed run. A mutation operation whose group fields are all query-only fields gets its `mutation` keyword replaced by `query`, with warning QUERY_FIELD_IN_MUTATION naming the paths. A mutation that mixes mutation fields and query fields is refused (GRAPHQL_VALIDATION_FAILED) before any group runs, with a correction naming `query { <group> { <field> ... } }`.

Tests: ComposedGraphQLDelegationTests "Query fields in a mutation". #bug