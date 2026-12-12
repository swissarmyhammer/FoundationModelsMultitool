---
comments:
- actor: wballard
  id: 01m9fzad4pcpk0kzy53f051g8q
  text: 'Done on main a3ad1cc0 (full run 5323 tests; review PASS; read by the lead). No rollback (the Keychain port cannot read or remove). A decline after a given secret is secretDeclinedAfterWrites (code SECRET_DECLINED): no MCP server was added or changed, and the Keychain keeps each named key (values never in the text). Any failure after a write in the tool names the kept keys too.'
  timestamp: 2026-12-10T12:37:15.030010+00:00
position_column: done
position_ordinal: ffffffffffb680
title: SECRET_DECLINED says 'Nothing changed' after a first secret was given
---
From the MCP edit lane (144b4947): when the user gives one secret and declines the next, the first Keychain write happened, so 'Nothing changed' is not true. Say what changed (or roll back the first write), test-first. #mcp