---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h64y260ht506ev397f8gne
  text: |-
    ### implement — stuck
    - evidence: unknownfacts-app 51764f0a (5109; only the known-state failures); main 365e5604 (5537 passed, but run with the step-5 pins, Extras 736ffe64; the next main full run verifies it on main's pins). One independent review of the first app commit, 6 findings fixed; the later fixes and the main commit had no second review
    - open: a host's own Extras GraphQLTool over MCPServersGraph, or a host that runs GraphQLGate.check itself, still gives field checks the raw secret
    - next: needs an Extras hook (a GraphQLEndpoint step that GraphQLGate asks first); asked of the coordinator. Also pending: the coordinator's yes/no on porting SecretArgumentPaths to the app line for ACPAgent's tunnel
  timestamp: 2026-12-10T23:55:50.214821+00:00
- actor: claude-code
  id: 01m9n25evq6vnjm4867etgq0z8
  text: 'Closed by the sweep (2026-12-12), DONE on main: 365e5604 and ff673363 are in main; ModelSecretValueCheck+HostChecks.swift gives the host check redacted arguments or refuses. Tests in MCPSecretValueHostCheckTests: graphQLBinding, extrasToolOverTheEndpoint, extrasToolOverTheComposedEndpoint, aSecretArgumentAtTheComposedDoor, aModelCallWithHiddenArgumentsIsRefused. The app branch has its own copy. Known limit: a host-run GraphQLTool or GraphQLGate.check calls field checks directly (Extras).'
  timestamp: 2026-12-12T12:03:10.839316+00:00
position_column: done
position_ordinal: fffffffffff880
title: 'SECURITY (app branch): a secret value reaches the host check before SECRET_VALUE_REFUSED'
---
From the app-branch review of ^cw9cwjp. On unknownfacts-app there is no SecretArgumentPaths, so:
- InnerCallGate.pass gives the host check the RAW arguments, and a headerSecrets value in tools.graphql reaches the check (and so a rule judge or a log) before SECRET_VALUE_REFUSED.
- The same order for a whole MCPServersTool added with addTool.
- The same for the Extras GraphQLTool over MCPServersGraph: field checks run first.

- [ ] Red tests: the host check never receives a secret value, at each of the three.
- [ ] Refuse before any check, or give the check redacted arguments.
- [ ] Say whether main has the same order at any of the three. #security #mcp