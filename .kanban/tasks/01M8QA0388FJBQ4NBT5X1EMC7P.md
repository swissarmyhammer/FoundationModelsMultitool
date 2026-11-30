---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffac80
title: 'A share always stays updated: remove the keepUpdated option'
---
From the TestudoApp coordinator (decision D224 of TestudoApp). The user said that Keep Share Updated is not a necessary option: a share always updates.

Brief: ../.briefs/share-always-updated/multitool.md

## What to do

- Remove the `keepUpdated` argument from `share session` and `update share` (SessionsToolShareOperations.swift).
- Remove `keepUpdated` from the GraphQL input objects and from the `SessionShareOptions` type of the schema (SessionsGraphShare.swift). Update the golden schema.
- Remove the line "Keep Updated: on/off" from the text of a share.
- `SessionShareOptions.keepUpdated` stays as a stored property for the wire format and for the sibling repos (TestudoApp and FoundationModelsACPAgent set it). Its value is always true: the defaults are true, and `update share` sets it to true.
- Update the tests and the sessions SKILL.md.

## Acceptance

- No agent or GraphQL client can turn off the update of a share.
- swift test passes.