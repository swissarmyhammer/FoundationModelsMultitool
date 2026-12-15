---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb380
title: 'runCode: shell.run with a commandID and no command reads the stored output through shell.read'
---
`tools.shell.run({ op: "read", commandID: "…", start: 1, end: 60 })` failed the whole snippet: Tool "run" is missing its required argument "command" (bench default24b, django-14155, coder session 01M9XF1KQP1P7RQP7EGBVQAADT).

Fix (forgiving): the forgiving bindings wrap shell.run: an argument object with a commandID (commandId, cmdId, outputId, runId) and no command (or alias) calls shell.read({ commandID, start, end }), mapping from/to, startLine/endLine, first/last and offset/limit (start = offset + 1, end = start + limit - 1); the result gets a note naming shell.read. A call with a command runs as before.

Tests: ShellRunReadsOutputTests. #bug