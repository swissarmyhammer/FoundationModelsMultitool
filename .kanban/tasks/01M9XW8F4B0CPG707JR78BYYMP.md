---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffc280
title: 'runCode: a Python conversion in a template placeholder, and repr/str in a snippet'
---
Bench default24b django-14999, the model building a Python script in JS: `${repo!r}` gave "Unexpected token '!'. Expected a closing '}' following an expression in template literal.", and `"REPO = " + repr(repo)` gave "Can't find variable: repr".

Fix:
- SnippetUnclosed.fStringConversionCandidates: one SnippetRepair candidate turns each template placeholder ending in `!r`/`!a` (with an optional `:fmt`) into `${JSON.stringify(expr)}` and `!s` into `${String(expr)}`, with a Repaired note.
- MultiTool.pythonLiteralLocals: the snippet wrapper declares `repr` (a Python literal: JSON string, True/False/None, list, dict, float('nan'/'inf')) and `str` (a string itself, else repr) as locals, not sandbox globals, so a snippet's own repr/str wins and the documented globals are unchanged.

Tests: SnippetUnclosedTests. #bug