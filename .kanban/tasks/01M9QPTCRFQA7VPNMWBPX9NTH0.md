---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffac80
title: A replaced direct-only tool shows the model the replacement's description and schema (ACPAgent)
---
Today a same-type replacement of a direct-only tool through the staged registry swap reaches the call path, but the model still reads the FIRST registration's name, description and schema, so it is offered agents it cannot start. Decided: the model reads what it can use. A replacement for a session replaces what that session's model is shown: description and schema of the replacement (the name stays). Red test first: register a direct-only tool, replace it for one session with an instance whose description and schema differ; that session's tool list shows the replacement's text and schema; another session still shows the first; the call path already uses the replacement. #bug #tools