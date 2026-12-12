---
comments:
- actor: wballard
  id: 01m9ezpesff2gh0sw8ebb22bhe
  text: 'Done on main 29c36b44 (full run 5284 tests; IntegrationTests built; review PASS). MCPServerPool.add(process:) takes StdioServerProcess.ShutdownHandle (pid state, a weak env reference, no command or args). env is not public; one private SpawnEnvironment holds it for a respawn and is dropped at a shutdown, shutdownAll, disable, trash or edit. A shutdown is final: respawn() then throws StdioServerProcessError.shutDown. Test: no object the pool reaches holds the env (gate on free).'
  timestamp: 2026-12-10T03:24:35.503480+00:00
position_column: done
position_ordinal: ffffffffffa580
title: 'StdioServerProcess keeps no readable secret: the pool holds a shutdown handle, env is not public (security)'
---
From ACPAgent: StdioServerProcess keeps env (resolved Keychain secrets) as a PUBLIC property for the life of the session, and MCPServerPool.add(process:) keeps each process, so a resolved token stays readable from the pool.
- [ ] MCPServerPool keeps only a shutdown handle (pid / process handle and the state that terminate and reap need), with no env and no arguments that can hold a secret.
- [ ] StdioServerProcess.env is not public; keep it privately only where a respawn needs it, and drop it when the process ends (and at a disable, trash or edit, which already drop the factory).
- [ ] Tests: after add(process:), no object reachable from the pool holds the env value (a gate on free, as the edit lane's secret test); shutdownAll still terminates and reaps.
- [ ] A named break for ACPAgent (its add(process:) and any env read); send the lines. #security #mcp