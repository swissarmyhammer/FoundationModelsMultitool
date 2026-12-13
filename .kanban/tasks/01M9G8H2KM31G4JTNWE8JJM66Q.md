---
comments:
- actor: claude-code
  id: 01m9n3mkzvtkr69ka7b5vh0x3d
  text: '2026-12-12: no longer gates the removal of the secret mechanisms: the user answered "Remove it (Recommended)"; the refusal, redaction, readings and caller trust go now in card 7bgcnjr. What stays here: remove the headerSecrets/envSecrets inputs from the MCP server API (the app stores secrets in the Keychain and config refers to them by a `keychain:` name): check with TestudoApp ^nkrzg3q what the app sends today.'
  timestamp: 2026-12-12T12:28:56.187709+00:00
- actor: claude-code
  id: 01m9nh1q7amqs42gg6qc7bcw6n
  text: |-
    ### implement — stuck (WAITS-ON-TestudoApp)
    Read-only check 2026-12-12 of /Users/wballard/github/swissarmyhammer/TestudoApp (HEAD 75a7fd86) and FoundationModelsACPAgent. The headerSecrets/envSecrets inputs are NOT removed: a host still sends secret values through them.

    WHO SENDS WHAT:
    - TestudoApp Sources/TestudoKit/State/MCPServerDraft.swift:489-492 (`valueInput()`): `let secrets = rows.filter(sendsSecret).map { Self.setting($0.key, $0.value) }`, then `.stdio` returns `["env": kept, "envSecrets": secrets]` and `.http` returns `["headers": kept, "headerSecrets": secrets]`. `secrets` holds the plain secret VALUES (a new/changed env var, and every header, since a header is always a secret: line 487). Reached through `addInput` (line 385) and `updateInput(from:)` (line 403), sent by `ToolsModel.saveMCPServer` (Sources/TestudoKit/State/ToolsModel+MCPServers.swift:315-322) via `MCPServerLibrary.add/update` (addMCPServer/updateMCPServer).
    - TestudoApp does not write the Keychain for MCP secrets: it writes only web API keys itself (ToolsModel.storeAPIKey with ICloudKeychainSecretWriter). Its docs say the opposite of the removal: features/decisions.md D239 (c) "The app can send the value through the endpoint. It does not need to write the Keychain itself" (user words 2026-12-04), ARCHITECTURE.md line 96 "A new or changed secret goes in headerSecrets or envSecrets, and the agent writes it to the Keychain". The note in D100 says (a) (the app stores an MCP secret itself, inputs removed) was taken by the coordinator 2026-12-10, but no code does it.
    - Card ^nkrzg3q does not exist in /Users/wballard/github/swissarmyhammer/TestudoApp/.kanban (only this card names it). The app needs a card first.
    - FoundationModelsACPAgent Sources: no sender. Only a test: Tests/FoundationModelsACPAgentTests/TestJudgeProductTests.swift:93 sends `headerSecrets: [{name: "Authorization", value: ...}]` in a graphql add; AppWrittenMCPSecretTests.swift:46 sends addMCPServer. AgentMCPServerSecrets (Sources/.../Settings/AgentMCPServerSecrets.swift:13, RoutedACPAgent.swift:955) implements the MCPServerSecrets port, which the inputs still use.

    WHAT TestudoApp MUST DO before this card can run: write the Keychain item itself for an MCP header/env secret (as for a web key, ACPAgent making `SecretItemName.mcpServer(_:_:)` public), send only `keychain:<name>` in `headers`/`env`, drop `headerSecrets`/`envSecrets` from MCPServerDraft.valueInput, and update D239/D100/ARCHITECTURE. ACPAgent then drops the headerSecrets use in TestJudgeProductTests:93. After that this card removes the inputs from the endpoint schema, registry add/update, tool-door corrective, docs/GUIDE.md, goldens, tests, and MCPServerSecrets if nothing else uses it.
    Worktree lane-secretsapi untouched; no commit.
  timestamp: 2026-12-12T16:23:16.970886+00:00
position_column: done
position_ordinal: ffffffffffffa880
title: Remove headerSecrets and envSecrets when the app stores MCP secrets itself (TestudoApp ^nkrzg3q)
---
Coordinator: when TestudoApp writes MCP secrets into iCloud Keychain itself and sends only the keychain: reference (its card ^nkrzg3q), REMOVE the headerSecrets and envSecrets inputs of addMCPServer/updateMCPServer (no alias). Then the only secret path is a keychain: reference. Waits for TestudoApp's word. #break #mcp #security #waits-on-testudoapp