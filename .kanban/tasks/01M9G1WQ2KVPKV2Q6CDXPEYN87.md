---
comments:
- actor: wballard
  id: 01m9g1xypyq71w7ac0hcnx366k
  text: 'Coordinator, 2026-12-10: DO NOW, as recommended: each input that carries a secret VALUE (headerSecrets, envSecrets, and any other) is refused from a caller with no viewer (graphql, the tool, runCode, the direct door) with a coded refusal whose correction says to ask the user; the mutation stays open with a keychain: reference (D100 a); a person keeps both. RED test through each door; the value reaches no log, undo entry or notice on the refused path. Independent security review; the lead reads the diff. Search all groups for other secret-value inputs.'
  timestamp: 2026-12-10T13:22:52.766204+00:00
- actor: wballard
  id: 01m9g8f60n18p33zxx5zhjpend
  text: 'Done on main f5e23659 (full run 5305; four security review rounds, the last PASS; read by the lead). SECRET_VALUE_REFUSED: headerSecrets/envSecrets from a caller with no viewer are refused at each door (mcpServers endpoint, composed sah, graphql tool, tools.graphql) BEFORE the gate, host checks, parse and engine, reading raw documents, variables, defaults and directive arguments; nothing written, no notice, no log, no echo. A person keeps both; a model keeps keychain: references. Open questions sent to the coordinator: external viewers; plain env/url values.'
  timestamp: 2026-12-10T15:17:08.757063+00:00
position_column: done
position_ordinal: ffffffffffbe80
title: A model can send MCP secret VALUES through graphql (headerSecrets, envSecrets) against D100 (d)
---
From the step 5 lane: the mcpServers GraphQL inputs addMCPServer/updateMCPServer take headerSecrets and envSecrets VALUES (MCPServersGraphSchema.swift ~:328-329), for the app's Settings. The mutations are personOnly: false, so a model's graphql call can send a secret value through the endpoint and needs no approval, while the tool path takes secrets by name only and asks the user. The user's D100 (d): 'No secret value goes through the endpoint or the tool: the user types a secret in the Settings scene, and the agent asks the user with an elicitation.'
- [ ] Decide with the coordinator/user: refuse headerSecrets/envSecrets from a caller with no viewer (a model), with a coded refusal that tells the model to ask the user (elicitation); a person (viewer) keeps them. This is not a personOnly mark on the whole mutation (that would narrow D100 a).
- [ ] Tests: a model's add with headerSecrets is refused and writes nothing; a person's add writes the Keychain. #security #mcp