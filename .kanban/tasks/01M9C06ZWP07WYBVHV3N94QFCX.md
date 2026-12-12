---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffed80
title: read file gives the whole text, or the lines from start to end (main 796fef9e)
---
User decision: "reading file isn't a page". Done on main 796fef9e (full run 4459). `read file` gives the whole text by default, or `start`/`end` (shared LineRange with `read shell`); no `first`/`after`, no line-default constant; the Rust-tool bounds offsetRange/limitRange are gone.