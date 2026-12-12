---
comments:
- actor: claude-code
  id: 01m9n3mkzvtkr69ka7b5vh0x3d
  text: '2026-12-12: no longer gates the removal of the secret mechanisms: the user answered "Remove it (Recommended)"; the refusal, redaction, readings and caller trust go now in card 7bgcnjr. What stays here: remove the headerSecrets/envSecrets inputs from the MCP server API (the app stores secrets in the Keychain and config refers to them by a `keychain:` name): check with TestudoApp ^nkrzg3q what the app sends today.'
  timestamp: 2026-12-12T12:28:56.187709+00:00
position_column: todo
position_ordinal: fa80
title: Remove headerSecrets and envSecrets when the app stores MCP secrets itself (TestudoApp ^nkrzg3q)
---
Coordinator: when TestudoApp writes MCP secrets into iCloud Keychain itself and sends only the keychain: reference (its card ^nkrzg3q), REMOVE the headerSecrets and envSecrets inputs of addMCPServer/updateMCPServer (no alias). Then the only secret path is a keychain: reference. Waits for TestudoApp's word. #security #mcp #break