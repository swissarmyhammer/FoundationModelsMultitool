---
position_column: todo
position_ordinal: fa80
title: Remove headerSecrets and envSecrets when the app stores MCP secrets itself (TestudoApp ^nkrzg3q)
---
Coordinator: when TestudoApp writes MCP secrets into iCloud Keychain itself and sends only the keychain: reference (its card ^nkrzg3q), REMOVE the headerSecrets and envSecrets inputs of addMCPServer/updateMCPServer (no alias). Then the only secret path is a keychain: reference. Waits for TestudoApp's word. #security #mcp #break