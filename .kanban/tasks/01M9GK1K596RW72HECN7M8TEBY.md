---
comments:
- actor: claude-code
  id: 01m9gs5e1362hazmqpqa9kvv1s
  text: |-
    ### implement — changed
    - evidence: main c78e0258 (full run uf-full2: 5415 passed, 1 known issue); app branch unknownfacts-app 0d3732e1 (full run red: 13 issues, 3 known, search-query parse tests; the two parse suites that were checked fail the same way at bare 0d7d35bd)
    - review: independent security review REVISE; the fixture finding fixed; the lead read the source diff
    - next: open choices sent to the coordinator: send/delegate for hinted MCP tools, contradictory hints, hints that drop a fact, first-read, WebTool declares no facts, Edit/Patch carry no read
  timestamp: 2026-12-10T20:08:55.075460+00:00
position_column: done
position_ordinal: ffffffffffcb80
title: 'An unresolved inner call gets every fact (fail closed): InnerCallFacts.unknown, MCP no-hint read, GraphQL mutation'
---
From ACPAgent (7456609e): InnerCallFacts.unknown = [.change], so a rule with actions [read] or [delete] does not select an unknown registry tool inside runCode. The decision (user 2026-12-07, 'the rule gate fails closed for an unresolved operation'): an unresolved call gets EVERY fact. Rules adds RuleWork.unknownFacts. Also: an MCP tool with no readOnlyHint may read, so it gets read too. #security #rules #runCode