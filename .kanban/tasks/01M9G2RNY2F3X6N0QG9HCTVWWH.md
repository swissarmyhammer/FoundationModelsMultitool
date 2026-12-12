---
comments:
- actor: wballard
  id: 01m9gmxkbp9vkey7855w6mjewk
  text: 'STALE (lead): the Extras fallback mark is internal at 6614ca1, so a generic fix needs a new Extras API; step 5 removes tools.sessions.show from the model, after which only a host shows a session (SessionsTool.perform gives the first page). Not worth an Extras API for a surface that goes at the release.'
  timestamp: 2026-12-10T18:54:44.086756+00:00
position_column: done
position_ordinal: ffffffffffc680
title: 'Code mode: tools.sessions.show({}) gives the first page, as the tool does'
---
From the show-session lane (aac90315): after the Extras fallback, a show with no id gives the first page of list sessions in the tool, but in code mode ToolInvoker.validate refuses tools.sessions.show({}) with 'missing its required argument id'. Make validate let the Extras fallback act (an absent or null id of an op that has a fallback), so code mode and the tool agree. Change the pinning test. #sessions #runcode