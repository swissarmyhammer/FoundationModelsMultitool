---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b0nk0cjtfsvfcwfz89w6pr
  text: |-
    Extras piece (2) is on main at e67ecf5 (2026-12-08), THE GATE:
    - `GraphQLGate.check(…, groupPaths: [responseKey: groupPath] = [:], isChildRun: Bool = false)`.
    - `GraphQLFieldWork.groupPath` and `with(groupPath:)`.
    - `GraphQLFieldMark(externalViewer:operation:parentOnly:)` and `.parentOnly`. A parentOnly field in a child run gives `CHILD_RUN` (`GraphQLFieldDenial.childRunCode`) before any check runs.
    - `GraphQLRootField.responseKey` (the alias, or the name).
    - `GraphQLFieldDenial.deniedRules` (`[DeniedRule(name:reason:)]`) shows in the message and in `extensions.deniedRules`.
    For the pre-pass: rewrite each group to its package document, then call `check` with `groupPaths` such as `["trash": "mutation.skills.trash"]` and `isChildRun`.
  timestamp: 2026-12-08T14:24:37.900193+00:00
- actor: claude-code
  id: 01m9b9a12cy3p7a44xpqr5pxet
  text: 'Extras d8cd576 (^q5m4fgp, 2026-12-08): `GraphQLFieldMark(…, parentOnly:, personOnly: Bool = false)`; `GraphQLFieldDenial.personOnlyCode = "PERSON_ONLY"`. `GraphQLGate.check` refuses a selected personOnly root field when `viewer == nil` (a model tool call or a snippet), before any check runs: "Only a person can select <groupPath or coordinate>. A model cannot answer for the person." Order: the external rule, then personOnly, then CHILD_RUN, then the checks. The pre-pass gets it through `GraphQLGate.check` with no change: pass `viewer: nil` for the `graphql` tool and for snippets. Add a test: a model''s `graphql` call to a personOnly field gives PERSON_ONLY and runs no group.'
  timestamp: 2026-12-08T16:55:36.268174+00:00
- actor: claude-code
  id: 01m9bbh5pg5k8azs66k2ebw8ne
  text: 'Extras (2026-12-08): the group path of a FEED is `subscription.<root field>` (for example `subscription.skillsChanged`), in the design at e2637d0. A generic `encoding<Source>(_:with:errorResponse:)` comes on Extras card ^7v0gsxe; when its id lands, drop the composer''s `mapping` and use it.'
  timestamp: 2026-12-08T17:34:27.536305+00:00
depends_on:
- 01M9ASADAWR2BJ09HED5Q9VA7N
position_column: done
position_ordinal: ffffffffde80
title: 'M3b: the gate pre-pass, the scope of each group, and the session group set'
---
Parent: 01M9AS4A1JGD26VDAXB976CX9Q. Design: Extras SHARED-SURFACES part 5; our half sections 4 and 5.
DEPENDS ON: M3; Extras step 1 piece (2), `GraphQLFieldWork.groupPath`, `GraphQLFieldMark.parentOnly`, and the rule-denial name and reason.
- [ ] The pre-pass, all or nothing: rewrite each group selection, run `GraphQLGate.check` on each package document with the viewer and the checks of the call, run the host hook `checkFolder(group:session:viewer:)` for each sessionFolder group, and run the child-run check of `parentOnly`. Only when nothing denies does any group run.
- [ ] `GraphQLFieldWork.groupPath` (for example `mutation.skills.trash`) is given to each check.
- [ ] A group that the session does not have: `UNKNOWN_GROUP`, naming the group and the session's groups. A sessionFolder group with no session: `SESSION_REQUIRED` with the group path.
- [ ] The external-viewer rule is per group.
- [ ] Tests: a denial in the second group means the first group did not run. #unified-namespace