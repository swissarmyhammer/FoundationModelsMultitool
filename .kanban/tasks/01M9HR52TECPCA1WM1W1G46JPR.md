---
comments:
- actor: wballard
  id: 01m9hw4kwzg9qgk2cyrd3ww5e6
  text: 'Done on main 3b8b8205 (5745 passed, 1 known issue; reading review PASS) and unknownfacts-app b04cd8a5 (reviewed; last commit not re-reviewed). 34 look-alike compare sites fixed on each line; schema{query:A} refused (DOCUMENT_LIMIT); a second crash fixed (a secret name given twice in add/edit mcp server). Follow-ups, not caller-reachable: Extras'' own tool needs the schema-definition refusal; look-alike git renames, removed-files set and secret names merge; a direct model call is decoded by FoundationModels, which merges look-alike keys; ComposedUnifiedSearch dedupes nouns in a Set.'
  timestamp: 2026-12-11T06:20:08.479219+00:00
position_column: done
position_ordinal: ffffffffffe480
title: 'SECURITY: look-alike strings compare equal (canonical equivalence), and a schema document crashes the engine'
---
From Extras' third security review, via the coordinator. Goes before every other card.
- [ ] Swift String ==, Set<String> and a String-keyed Dictionary call canonically equivalent strings equal (U+037E and ';'; K and the Kelvin sign; NFC and NFD e-acute). Every compare of a CALLER's text uses exact scalars or UTF-8 bytes: JSONTextCheck's duplicate keys, the composed endpoint's overlap (response key) refusal, the secret key names, SecretArgumentPaths, step 5's verb and alias matching. List the sites. Red tests with the three pairs.
- [ ] The document schema{query:A} kills the process in the engine (force-cast of a schema definition): refuse a document with a schema or type definition before each parse, coded. Red test.
- [ ] unknownfacts-app (a new app id after a1f323a2, or the answer 'none on the app line'), then main. #security #graphql #crash