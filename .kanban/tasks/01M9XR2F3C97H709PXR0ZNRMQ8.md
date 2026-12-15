---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffbf80
title: 'graphql: a search argument by another name, and an operation name that names no operation of a one-operation document'
---
Bench default24b django-14915 / django-14997: 'has no argument "query"' on commits, and 'Unknown operation named ...'.

Fix (general):
- `SearchArgument` (on ArgumentRename): a field with exactly one String argument named a search word (query, search, grep, pattern, text, match, contains, message, q) takes another of those words in its place (SEARCH_ARGUMENT_MATCHED).
- ComposedGraphQLSchema.ignoredOperationName: a document of one operation whose operationName names no operation runs that operation (OPERATION_NAME_IGNORED). Two operations stay an error.

Tests: SearchArgumentTests, ComposedGraphQLDelegationTests, UnifiedGraphQLToolTests. #bug