---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffc080
title: 'runCode: the file of a list item answers .path and .filePath as the path itself'
---
Live django-14997, five failures in a row: `r.items.find(i => i.file && i.file.path.includes("sqlite3"))` gave "undefined is not an object (evaluating 'i.file.path.includes')". The forgiving item proxy answers `file` with the item's `filePath`, a plain string, which has no `.path`.

Fix (MultiTool+ForgivingBindings): each path string read through a file name of a list item (file, filePath, path, filename, own or aliased) is recorded, and String.prototype gets non-enumerable `path` and `filePath` getters that answer the string itself only for a recorded path, as line numbers already answer string methods. The path stays a plain string, so ===, typeof, JSON and Set keys keep working.

Tests: SymbolResultReadAsItemTests. #bug