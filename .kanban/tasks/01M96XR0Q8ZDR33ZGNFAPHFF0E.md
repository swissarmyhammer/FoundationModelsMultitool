---
assignees:
- claude-code
position_column: todo
position_ordinal: 8f80
title: An external client learns nothing about a hidden session from cursors, filters and change feeds
---
## Why

The security review of the search leak (950b9ee0, ad24d61d; comment on ^kadh1g6) found five older faults against the same rule: an external client learns nothing about a session that it cannot see. They are on origin/main. The reviewer found them in the code and did not run them.

Start after the findings of ^kadh1g6, because the same files change there.

## What

The paths are below `Sources/FoundationModelsMultitool/Capabilities/Sessions/`, with the lines of ad24d61d.

1. `SessionsGraphChanges.swift:279`: `Query.cursor` has a sequence number that counts the changes of all sessions. A client that can see no session reads it again and again, and learns the number and the time of hidden changes. Make the cursor of an external client say nothing about the changes that it cannot see. The cursor must still work for a resume, and `RESYNC_REQUIRED` must stay correct.
2. `SessionsGraphSchema.swift:268` and `:269`: the filters `parentId` and `startedById` take a hidden id. A client that owns a fork of a hidden original gets the fork for the hidden id, and an empty list for a missing id. Decide if the link from the visible fork to its hidden parent is visible in other fields too, and use one rule for all of them.
3. `SessionsGraphExternal.swift:526`: `externalSessionChanges` sends the row of the source again after a continue. The client gets a row with no changed field, and learns that a continue made a hidden session, and when.
4. `SessionsGraphChanges.swift:297`: a `changes` subscription keeps the viewer of its start. When a different client takes a session later, this client still gets the id and the time of each change. Read the access again for each event.
5. `SessionsGraphTypes.swift:232`: the title of a visible fork can tell the name of a hidden session (`alpha-fork-2`). The cause is in FoundationModelsRouter (`SessionDefaultTitle`). It goes to the coordinator; here only the decision is recorded.

## Design first

For item 1, send the coordinator the form of the cursor before code, because TestudoApp and other clients keep cursors.

## Tests

- For each item, two directories: one with the hidden session and one without it. The full answers and the events of the external client are the same.
- An external client that can see no session, and one that can see some.
- The agent and a user device get the same answers as before.
- Each order of events is fixed. No test waits for a time. #bug