---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bnjaxetbysyepmkfnata66
  text: |-
    HELP CARD (self-contained). Branch `help/01M997DM`, from origin/main.
    Files: Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsToolTranscriptCursor.swift (`anchor(of:)`) and its tests (Tests/.../SessionsToolTranscriptCursor*Tests.swift or a new one).
    Acceptance:
    - A fake host gives each message the session date and adds one record between two pages. The message cursor of page 1 still gives page 2.
    - A real change of the anchored message still refuses the cursor.
    - The date is no longer part of the anchor.
  timestamp: 2026-12-08T20:29:51.406037+00:00
position_column: done
position_ordinal: fffffffff980
title: The check of a message cursor must not read a date that a host can change
---
From the work on card 01M96RTSA310CA972S1P0JA6SB (b94d300e).

The check of a cursor of a message with no entry id (`SessionsToolTranscriptCursor.swift`, `anchor(of:)`) reads the kind, the date, the author, the title and the text of the message and of the message before it. Today only the messages of this server's own sessions reach the check, and their dates do not change. ACPAgent gives each entry of an external session the date of the whole session (`AgentSessionImporter+ExternalSessionHost.swift:165`, `lastDate ?? modified`), which changes at each new record. The turn check had this fault and b94d300e removed the date from it.

Failure when a host gives the messages of an external session with the session date: each new record refuses the message cursor, and the model reads page 1 again and again.

- [ ] Remove the date from the message anchor, or use it only when the host says that the date belongs to the entry.
- [ ] A test with a fake host that gives each message the session date and adds one record between two pages: the cursor stays. #sessions