---
assignees:
- claude-code
position_column: todo
position_ordinal: a380
title: The files operation delete has the canonical name remove
---
## Why
The contract: `remove` is the standard verb of a removal. The `files` operation `delete` (`Capabilities/Files/FileNames.swift:75`) has `delete` as its canonical name and `remove` in its word list (finding of Extras, coordinator 2026-12-07).

## Work
- [ ] The canonical name becomes `remove` (code mode `tools.files.remove`), with `delete`, `rm`, `del`, `unlink`, `erase` and `trash` as its other words, so no caller breaks (D86).
- [ ] The texts, the guide, the goldens and the tests that name `files.delete`.
- [ ] Check siblings on origin/main for `tools.files.delete` and give the coordinator the lines (an alias keeps them working).

A label change; it goes with the names work of 01M98APTVSZE603RZFE4RAPJZJ.