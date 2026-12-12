---
assignees:
- claude-code
comments:
- actor: wballard
  id: 01m9hr4epwj6afxc4h4bw2mn3f
  text: 'Done on main aac779db (5710 passed, 1 known issue; reading review PASS) and unknownfacts-app a1f323a2 (reviewed PASS). Verified bypass: with null first and the secret second the redaction returned the raw secret. A JSON text with a duplicate key is not read (DUPLICATE_KEY); a zero byte fails closed; a BOM no longer passes. Public: JSONTextCheck, JSONTextRefusal, Map.decodingJSON (move to Extras).'
  timestamp: 2026-12-11T05:10:08.860275+00:00
position_column: done
position_ordinal: ffffffffffe280
title: 'SECURITY: duplicate JSON keys may hide a secret from the redaction'
---
From the review of the Map decode backport (older, not verified): {"headerSecrets":null,"headerSecrets":"X"} may pass the redaction or the refusal, because a decoder keeps one of the two keys and a later reader may keep the other.

- [ ] Red test first, at the redaction, the secret refusal and the field-check wrapper.
- [ ] Fail closed on a JSON object with a duplicate key.
- [ ] main and unknownfacts-app. #security #mcp