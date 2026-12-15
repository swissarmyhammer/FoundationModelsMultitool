---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffb480
title: 'runCode: a snippet that ends inside an open construct names it; a template string closed with a quote is repaired'
---
"The snippet failed: Unexpected EOF (line 1)" came up 3 times (bench default24b, django-14017, django-14534 x2): a template string opened with ` and closed with " before `});`. The error named only the line where the string opens; the whole snippet was lost.

Fix: `SnippetUnclosed` scans the snippet (strings, template strings with ${} nesting, comments, regex literals, brackets) and names the innermost construct left open, with its line, column and (for a template string) how its text ends; the parse error carries it as the hint. Repair: `templateCloserCandidates` turns each quote of the open template string that ends its line before only closers into a backtick; SnippetRepair runs it only when it is the one candidate that parses, with a "Repaired:" note.

Tests: SnippetUnclosedTests. #bug