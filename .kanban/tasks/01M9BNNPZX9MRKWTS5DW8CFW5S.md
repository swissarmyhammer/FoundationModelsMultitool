---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9carpdj0de9kmt0rm5cjptr
  text: |-
    HELP CARD for agentviewkit-0b (2 of 3, after ^4k4ay5y; it is the same file). Branch `help/w8cfw5s`.
    Files: Capabilities/Files/GlobEngine.swift (GlobPattern.segmentMatch, tryRecursiveMatches) and the glob tests.
    Acceptance:
    - the matcher's steps are bounded by the pattern length times the name length;
    - a step-count test hook shows that `*a*a*a…` on a long name that does not match ends in a bounded number of steps (no clock);
    - all glob and exclude tests stay green.
  timestamp: 2026-12-09T02:40:19.890859+00:00
position_column: done
position_ordinal: ffffffffff80
title: Glob matcher with no exponential backtracking
---
Priority: low (coordinator, 2026-12-08). The glob matcher (`GlobPattern.segmentMatch` and `tryRecursiveMatches` in Capabilities/Files/GlobEngine.swift) backtracks. A pattern such as `*a*a*a…` against a long file name can take exponential time. The old 1000-character pattern cap never protected against it.
- [ ] A matcher whose number of steps is bounded by the length of the pattern times the length of the name, for example the standard two-pointer wildcard match for `*` and `?`, and a set of states for `**` across segments.
- [ ] A test: `*a*a*a…` (for example 40 stars) on a long name that does not match finishes within a stated bound of steps. Count the steps through a test hook; use no clock.
- [ ] The behaviour stays the same: the existing glob tests are green, also the case and Unicode exclude rules.
#files