---
comments:
- actor: wballard
  id: 01m9fvrefmb1wt55j0fr4qh3jt
  text: 'Done on main b14094f2 (full run 5296 tests; review PASS). Test-only: our side passes each port error through; a host''s CodedError keeps its code, message and correction through the mcpServers endpoint, sah and the tool; a plain error gives INTERNAL. ACPAgent b1f2493c codes its secret refusals.'
  timestamp: 2026-12-10T11:35:00.852926+00:00
position_column: done
position_ordinal: ffffffffffb180
title: A host's CodedError from the secret port keeps its code through the mcpServers endpoint and tool (test)
---
From TestudoApp: ACPAgent's SECRET_NOT_OWN_ITEM / SECRET_SHARED_ITEM must reach the app with their codes, not INTERNAL. Our MCPServersGraph.coded maps only MCPServerRegistryError and passes each other error on; the tool catches any CodedError. Add a test: a stub secret port throws an Extras CodedError (code, message, correction); the mcpServers endpoint's add/update give that code, and the tool's answer gives that code and correction. If the registry wraps the port's error (for example in literalSecret or secretDeclined), unwrap it so the host's code survives. #mcp #tests