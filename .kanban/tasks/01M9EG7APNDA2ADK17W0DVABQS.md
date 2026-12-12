---
comments:
- actor: wballard
  id: 01m9ehr5g4eej722gsfjdv7t4p
  text: 'Done on main 5ec2651a. PackageDoorGate runs the gate on EVERY call at every door (execute and subscribe) of mcpServers, snapshots, files, sessions, git and environment; every denial code is final; tests count 0 engine calls and an unchanged store per code. Open: the gate rebuilds the schema per call (now for every caller; twice through the composer); asked Extras for a check that takes a built schema.'
  timestamp: 2026-12-09T23:20:51.460757+00:00
position_column: done
position_ordinal: ffffffffff9b80
title: A gate denial is final at each package door (point 4 of direct-endpoint-gate)
---
Point 4 of /tmp/sah-shared/direct-endpoint-gate.md: a denial of the gate is FINAL at the door; never pass a denied document on to the engine (fail open). Today UnknownCallerRefusal.swift runs the gate only for an unknown caller and returns its response ONLY when the code is UNKNOWN_CALLER: for any other denial (GATE_CANNOT_CHECK, GRAPHQL_PARSE_FAILED, GRAPHQL_VALIDATION_FAILED, ...) it returns nil and the document goes on to the engine.
- [ ] At the door of mcpServers, snapshots, files and sessions: return the gate's response for EACH code it gives (Extras main d694dea gives the endpoint's own codes for parse and validation).
- [ ] Test: a document the gate denies reaches no resolver (a count of resolver calls is 0), for each code, at each door.
Lane: with the hints (^czc4h6x), which already changes these lines. #security #gate