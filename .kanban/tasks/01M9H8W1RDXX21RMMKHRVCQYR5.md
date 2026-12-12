---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9hdaqb4asdt4x2ghraz017d
  text: |-
    ### review — clean
    - evidence: main db72a571 (ca-full: 5572 passed, 1 known issue); unknownfacts-app ebbe1cd8 (only the known-state failures); two independent reviews, findings fixed; the last fix has a red test but no further review
    - open, sent to the coordinator: a child of a refused session; a person's call that carries a broken session; check and change are not one step (Hooks); the app line's host field-check wrapper redacts by key only
  timestamp: 2026-12-11T02:01:19.972819+00:00
position_column: done
position_ordinal: ffffffffffdb80
title: 'SECURITY: a not-available snapshots caller is refused for every session; port the public redaction to unknownfacts-app'
---
Both decided by the coordinator (2026-12-10). Takes the next free lane slot.

- [ ] A session whose snapshots are not available (the CALLER) is refused SNAPSHOTS_NOT_AVAILABLE for EVERY session it names (diffs, take, rollback, list). Today the check is on the named session only. main and unknownfacts-app. Red test first.
- [ ] unknownfacts-app gets the public redaction of main: SecretArgumentPaths and redaction(of:), so ACPAgent's tunnel can wrap its GraphQLGate.check. #security #snapshots #mcp