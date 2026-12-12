---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffdd80
title: 'The shell noun tool: run, read, search in the @Operation form'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Coordinator: START NOW (2026-12-08), the decided shapes.
- [ ] A `shell` operation tool (OperationDescribing) with the operations:
  - `run <command>`, with the verb family aliases `start` and `use`;
  - `read`: the stored output by line number or range;
  - `search`: the stored output, by text or a regular expression.
- [ ] Each operation reuses Execute, getLines and grepHistory (Capabilities/Shell), not copies. The argument names come from the lane F tables (ShellNames).
- [ ] Built BESIDE: the shell verbs stay until step 5. `exposure:` is added when Extras piece (3) lands.
- [ ] Tests. Send each shape to ACPAgent and TestudoApp before the push. #unified-namespace #shell