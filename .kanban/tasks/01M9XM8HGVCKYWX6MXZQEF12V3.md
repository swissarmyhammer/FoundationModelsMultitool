---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb780
title: 'runCode: tools.graphql.&lt;member&gt;(…) calls tools.graphql; a member of a sibling tool function gets a hint that names the function'
---
`tools.graphql.query('{ kanban { show(...) {...} } }')` failed with "tools.graphql.query does not exist. Call tools.sessions.replyMessage instead." (bench default24b, django-14667): `graphql` is a function, not a group, so the hint fell to the fuzzy search across every group.

Fix: (a) tools.graphql is a Proxy: a member it does not have (not `then`) calls tools.graphql with the same arguments, so .query/.run/.execute/.exec/.request work. (b) UnknownToolHint: a member of a sibling tool function (graphql, runCode, searchTools) gets tier `function` and the text "tools.<x> is a function, not a group: call tools.<x>(...)", with no suggested path, before the fuzzy search.

Tests: UnifiedGraphQLToolTests, VerbAliasHintTests. #bug