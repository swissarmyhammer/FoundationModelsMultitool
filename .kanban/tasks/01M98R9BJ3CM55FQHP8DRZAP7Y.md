---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9fvj4txkkwps7fstjdagz3b
  text: 'DONE at 302dceb6 (with a027151e and 89ce96b2): MultiTool.Builder.withInnerCallCheck, InnerCall, the check in ToolInvoker.invokeNoting, the tests, and the hook in docs/GUIDE.md.'
  timestamp: 2026-12-10T11:31:34.365618+00:00
position_column: done
position_ordinal: ffffffffffa880
title: A host checks each call inside a runCode snippet before it runs
---
## Why
The rule gate design of ACPAgent (accepted, coordinator 2026-12-07): a call INSIDE a `runCode` snippet, and the shell spawn of an inner `tools.shell.execute`, have no hook. The inner calls run from JSC callbacks, outside the task tree, so the host can check only the whole snippet text. This is the last hole of the rule gate (an open security finding of the host). The host passes `RuleGate.check(_:inside: snippetVerdict)` of FoundationModelsRules (f63364b: `RuleWork.toolCall`, `.shell`).

## Design (sent to the coordinator)
- `InnerCall { path, op, argumentsJSON, isReadOnly }`, `InnerCallVerdict { allow, deny(code:message:) }`, `InnerCallCheck = @Sendable (InnerCall) async -> InnerCallVerdict`; a Builder method `withInnerCallCheck(_:)`; nil = as today.
- The check runs in `performInvocation` (MultiTool.swift) after the marshal and before `ToolInvoker.invokeNoting`; a denied call does not run. `tools.shell.execute` is covered at the call (path `shell.execute`, the command in the arguments).
- A denial rejects the promise with "<code>: <message>"; a log record with the tool name and the code, no arguments.

## Work
- [ ] The types, the Builder method, the call in `performInvocation`.
- [ ] Tests: a denied `tools.shell.execute({command: "touch <marker>"})` makes no marker and the snippet sees the code and the message; an allowed one makes it; `isReadOnly` true for files.read and false for files.write; no check = unchanged.
- [ ] The guide: the hook, the order (whole snippet first, then each call), what a snippet sees.
- [ ] The lines for ACPAgent to the coordinator.

Order: after the Extras/Router pin step, before the rest of the review column.