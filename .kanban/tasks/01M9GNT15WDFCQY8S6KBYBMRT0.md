---
comments:
- actor: claude-code
  id: 01m9gy4738c7gxpx0rwhq3hpq1
  text: |-
    ### review — clean
    - evidence: main 1234ed44 (full run na-full: 5449 passed, 1 known issue); unknownfacts-app 5c926ddb (known-state failures only); independent security review PASS
    - cause: the resolvers read the disk with no owner (timelineCheckpoints, diff); the fix runs the store's checkpoints(sessionKey:owner:) check before and after each read, and at each subscription event
    - open: a session that is not an owner of the key can still read the disk (Hooks fix: /tmp/sah-shared/hooks-store-owner-card.md); a host working-directory resolver would close part of it but adds public API; another session's id runs as that session (the user's question under D100 (a))
  timestamp: 2026-12-10T21:35:38.088664+00:00
position_column: done
position_ordinal: ffffffffffce80
title: 'SECURITY: the snapshots group of a session in the not-available state lists another work tree''s checkpoint; give SNAPSHOTS_NOT_AVAILABLE'
---
From ACPAgent lane E2 on step5-old-surface c3800b0e: after a working-directory mismatch or a timeline conflict, the old verb list gave SNAPSHOTS_NOT_AVAILABLE with its cause; the group's snapshots { list } ignores that state and gives the checkpoint of the second owner of the key, from another work tree. The group's list, show, rollbackSnapshot (and the baseline item, ^cz1h3wz) must give SNAPSHOTS_NOT_AVAILABLE with its cause, never another owner's item. ACPAgent's red tests: HookCompositionTests.aSessionWithAWorkingDirectoryMismatchEndsItsTurnWithNoSnapshots, aSessionWithATimelineConflictEndsItsTurnWithNoSnapshots. #security #snapshots #graphql