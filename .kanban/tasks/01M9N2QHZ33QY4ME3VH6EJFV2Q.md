---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n3gm8yzjbr5cgm5b8crhqj
  text: 'Closed (2026-12-12), OBSOLETE: the secret-check hardening of card 49mpw19 is not ported (user: no redundant security; rule grain "One event per call"; secret mechanisms go with the secret value fields, card 8jjm66q). The WIP (56354b03) is archived as a tag. Result of the run for the record: main lacks 15 key forms, unread-variable secrets and 2 redaction cases; the user chose not to add more of this.'
  timestamp: 2026-12-12T12:26:45.406801+00:00
position_column: done
position_ordinal: ffffffffffff8380
title: 'Archive of card-49mpw19: its secret-check tests run on main'
---
Extract the tests of the four commits of old branch card-49mpw19 (c8c911df, 1c40f319, 06a5ec7d, e382d276), run them on main in a new test file, port any source behaviour main lacks, check the snapshot doc comments. Report per commit: covered / ported / dropped.