---
comments:
- actor: wballard
  id: 01m9hx4611xc6591qjaa5ajg6w
  text: 'Coordinator: this is the GATE STEP, right after the step 5 window, one coordinated break for Rules, us and ACPAgent. Prepare it on a branch from main; do NOT merge into main before the window (step 5''s id is cut from main). Step 5''s one new id goes with our own fixes on Extras 076bc6ae.'
  timestamp: 2026-12-11T06:37:22.849969+00:00
- actor: claude-code
  id: 01m9n3gdetvp6s5rzeq4thf0zt
  text: 'Closed (2026-12-12), OBSOLETE by the user''s decision (rule grain "One event per call"): a rule sees a whole `sah` call as one session lifecycle event; the per-field gate, field marks and argument resolution are removed in every package, so taking and wiring the Extras gate API (executableSchema, rootArgumentsJSON, our limits and JSON check removed) is not needed. The removal is card for the per-field gate (see the new card).'
  timestamp: 2026-12-12T12:26:38.426252+00:00
position_column: done
position_ordinal: ffffffffffff80
title: 'Take Extras c4841c74 (gate security fix, BREAKING): executableSchema, rootArgumentsJSON, and remove our limits and JSON check'
---
Extras main c4841c74f6c8e00ff0702f2f72e2e51da632e935 has the gate security fix. Read /tmp/sah-shared/extras-gate-fix-c4841c7.md.
- [ ] Our composer gives GraphQLEndpoint.executableSchema; NestedFieldProof.swift:138 filters on rootArgumentsJSON.
- [ ] Remove our document limits and JSONTextCheck / Map.decodingJSON where Extras now has them (not kept beside them).
- [ ] Starts after ^b3ak3h2 is on main. The app-pin branch id comes from Extras later. #security #graphql #extras #break