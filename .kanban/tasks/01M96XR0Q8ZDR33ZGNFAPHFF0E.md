---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96xrtmfzv0cgcqk0x736pg5
  text: |-
    ### Decisions of the coordinator (2026-12-06)
    - Do items 2, 3 and 4 first. They need no change that a client sees.
    - Item 2: a filter on a hidden id gives the same answer as an id that does not exist.
    - Item 3: no second row for the source when the continue made a hidden session.
    - Item 4: a subscription tests the access at each event, not only at its start.
    - Item 1: send the design of the cursor to the coordinator before code.
    - Item 5: Router has a card. The default title counts only the names that the starter can see. Nothing to do here.
  timestamp: 2026-12-07T00:17:00.559872+00:00
- actor: claude-code
  id: 01m96ze8ya93evm3n6af318vgb
  text: |-
    ### The snapshots endpoint has the same two faults (2026-12-06)
    Found in the work on 955e10c4, from a read of the code: the `changes` subscription of the `snapshots` endpoint (SnapshotsGraphChanges.swift:282) keeps the viewer of its start, and its cursor also counts all changes. Add them to this card: the access at each event in the same way as for the sessions, and the cursor in the same design as item 1.
  timestamp: 2026-12-07T00:46:11.914665+00:00
position_column: doing
position_ordinal: a080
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