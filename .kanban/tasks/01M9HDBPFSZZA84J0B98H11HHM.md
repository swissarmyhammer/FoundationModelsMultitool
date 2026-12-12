---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9hehw0x7t9nv8bwvcmwdsr3
  text: |-
    ### paused for ^pv9dcj6 (the crash)
    - local, not pushed: card-8h11hhm-app 651ab9cb (a person is not a caller), f8e3ba0e (field checks get the full redaction); full run: known state only; reading review REVISE, fixes not written
    - findings: (1) a model's args like --env-secrets make a host field check see only the mark, so a deny passes (also main: given to ^aa43s01); (2) redacted JSON loses sorted keys and escapes slashes; (3) take/rollback of a replaced Router session skips the host-session check; (4) stale docs; (5) missing subscription tests
    - main part not started
  timestamp: 2026-12-11T02:22:42.717032+00:00
- actor: claude-code
  id: 01m9hj6hymahtnm5074dpa3e01
  text: |-
    ### review — clean
    - evidence: main 1cdf45cf (pc-full: 5618 passed, 1 known issue); unknownfacts-app d08d6d40 (only the known-state failures); reading reviews PASS
    - a person (userDevice) is not a caller for the snapshots refusal; the named session is checked for take and rollback; field checks refuse a non-person call whose arguments the redaction hides
    - left: stale snapshot doc comments on the app line
  timestamp: 2026-12-11T03:26:26.260577+00:00
position_column: done
position_ordinal: ffffffffffde80
title: 'SECURITY: a person is not a caller for the snapshots refusal; the app line''s host field-check wrapper uses the full redaction'
---
Coordinator's decisions after ^rvcqyr5 (2026-12-10).

- [ ] A person (a userDevice viewer) is not a caller for the not-available refusal; only a model's call is refused. Red test: a person still reads and rolls back a healthy session when the session in their call is a broken one. The doc says that this rests on the userDevice trust, which is the user's open question (a stdio connection with no header). main and unknownfacts-app.
- [ ] unknownfacts-app: the wrapper for host field checks uses main's full redaction, not redaction by key only. #security #snapshots #mcp