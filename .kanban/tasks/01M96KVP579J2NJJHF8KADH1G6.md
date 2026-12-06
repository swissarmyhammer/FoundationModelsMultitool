---
comments:
- actor: claude-code
  id: 01m96rh94rvf8pc8hnmh7ky2jd
  text: |-
    ### The code table — accepted by the coordinator (2026-12-06)
    - NOT_FOUND replaces INVALID_SESSION_ID for a reference with no match.
    - INVALID_SESSION replaces INVALID_SESSION_ID for a text in no id form, and INVALID_VALUE, INVALID_TAG, MISSING_TAGS, INVALID_FOLDER and BLANK_TEXT.
    - INVALID_QUERY replaces BLANK_TEXT of a search query.
    - EXTERNAL_CLIENT_READ_ONLY replaces UNTRUSTED_CLIENT.
    - Condition: for each old code that becomes INVALID_SESSION, the message names the parameter and the rule that it broke, and a test proves it.
    - The list of old and new codes is in the documentation of the endpoint version in the code, and on this card. The version goes from "1" to "2". The feed gets the aliases `sessionsChanges` and `since`.
  timestamp: 2026-12-06T22:45:30.392004+00:00
depends_on:
- 01M96KVKJSZGD0TSFJP00QD8CW
position_column: doing
position_ordinal: '9880'
title: 'Session catalog 5: the change feed names and the shared error codes'
---
## Context

A session is a catalog noun (decision of the user, 2026-12-06). Read the section "The session" of `TestudoApp/features/catalog-contract.md` (TestudoApp `eef8a689` or later) before you start; it is the contract of this task. The code of the `sessions` tool and endpoint is in `Sources/FoundationModelsMultitool/Capabilities/Sessions/`. The names are in `SessionNames.swift` (a `NounAliasTable` of Extras).

General rules: no caller breaks (rule 3: an old name stays as an alias when its arguments and its result agree; if they do not agree, the old field stays as its own field). The tool and the endpoint have the same parameter names and aliases. Make each test deterministic. One build at a time.

## What

- The subscription `changes(after:)` has the aliases `sessionChanges` and `sessionsChanges`, and `since` for `after`. The query `cursor` stays. The item is the shared `IDChange` type (`cursor`, `at`, `added`, `changed`, `removed`). A cursor that cannot resume gives `RESYNC_REQUIRED`. Change only what is different today.
- The error codes: use the shared code where the finding is the same. `NOT_FOUND` for an id that names no session; `INVALID_SESSION` for a value that is not valid (decide for each of `INVALID_SESSION_ID`, `INVALID_VALUE`, `INVALID_TAG`, `INVALID_FOLDER`, `BLANK_TEXT`, `MISSING_TAGS` if it is this finding, and list your decisions in the task); `EXTERNAL_CLIENT_READ_ONLY` for a write that an external client cannot do (today `UNTRUSTED_CLIENT`, where the finding is the same). A code that only a session has stays.
- When a code changes, increase the `version` of the endpoint, and put the old and the new code in the changes list.

## Design first

Send the coordinator the table "old code, new code, reason" before code. Continue with your recommendation.

## Tests

- Each changed code, in the tool and in the endpoint.
- The `version` test. #tool-consistency