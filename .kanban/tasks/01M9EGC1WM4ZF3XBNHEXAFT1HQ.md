---
comments:
- actor: wballard
  id: 01m9eggq0nh2acy7mhdzrdqkh8
  text: 'Extras rule (safety-required now 19dcc69): personOnly: true and parentOnly: true are the DEFAULT for a mutation; false only with a one-line reason. A mutation that grants a capability, touches a secret, changes a setting or a rule, or adds or removes a server, marketplace, agent, skill or schedule is person only (so mcpServers add/edit/trash/enable/disable are person only). Before our merge: add our rows to /tmp/sah-shared/model-change-table.md with the output of GraphQLCatalogGroupConformance.modelChanges(of:) beside them.'
  timestamp: 2026-12-09T22:59:18.677952+00:00
- actor: wballard
  id: 01m9ejjjdym987bq3bznr2w8g3
  text: 'Before writing our rows in /tmp/sah-shared/model-change-table.md, read /tmp/sah-shared/model-change-rule.md: the marks STATE what a model could do before 2026-12-09; the user''s D100 (a): ''The agent can do everything''.'
  timestamp: 2026-12-09T23:35:16.670398+00:00
- actor: wballard
  id: 01m9ejjqmw6ezazfqndd5ysh87
  text: 'CORRECTION (model-change-rule.md, 2026-12-09 17:30, which REPLACES the ''person only is the default'' rule above): STATE the behaviour of main before 2026-12-09; do not narrow or widen. A mutation that a model could run through graphql gets personOnly: false; one that a child run could run gets parentOnly: false; true only where it was refused before (a CHILD_RUN refusal, a PERSON_ONLY field). A write that we think should close for a model stays open, with a row marked ''FOR THE USER'' and the reason (user D100 (a): the agent can do everything). Kept: the rule gate on each door, UNKNOWN_CALLER, a final denial, no secret through a tool. A branch that closes a model write that worked yesterday does not merge.'
  timestamp: 2026-12-09T23:35:22.012573+00:00
- actor: wballard
  id: 01m9etg6csn06v194v29r9m0hb
  text: 'Done on main ac254332 (Extras 9969799, CodeContext e10cda3, Router 09cfbe4; full run 5234 tests; review PASS, no narrowing). Every mutation of files, snapshots, sessions and mcpServers: personOnly false, parentOnly false (as before 2026-12-09). The package door''s isChildRun comes from ToolContext.parentSessionID. modelChanges output is pasted in /tmp/sah-shared/model-change-table.md.'
  timestamp: 2026-12-10T01:53:47.417330+00:00
position_column: done
position_ordinal: ffffffffffa180
title: 'Extras safety break: no default for safety parameters (named break, after the window)'
---
Extras branch safety-required deb1c52 (on window 213c738; lands after the window). No default any more for: RunPlane(userPresence:), GraphQLGate.check(isChildRun:), GraphQLTool.init(checks:), API.respond/subscribe(nameHints:), CatalogTags.write/untag(check:). A MUTATION mark states personOnly: and parentOnly: (a query mark uses GraphQLFieldMark.query(...) or init(operation:)); derivedFieldMarks needs personOnly:/parentOnly: sets. Our ~36 lines: /tmp/sah-shared/extras-safety-breaks.md, section FoundationModelsMultitool (the compiler is final).
- [ ] State each value from the facts (which mutations are person-only or parent-only), not the old default; list each choice.
- [ ] Use GraphQLCatalogGroupConformance.modelChanges(of:) in a test that pins what a model may change in each group.
Order: behind the MCP edit lane and the hints lane. Prepare on a branch; merge at Extras' window. #break #extras #security