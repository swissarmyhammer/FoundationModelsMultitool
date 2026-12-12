---
comments:
- actor: wballard
  id: 01m9gq25jh4vw0020ehytgjb0m
  text: Done on step5-old-surface f47c0b76 (contains main 9bb192f8; full run 5328; review REVISE 8 findings, all fixed). Snapshot.kind (BASELINE, CHANGE); the baseline is the last item of snapshots { list }, null trigger/files/at/owner/changes; rollbackSnapshot takes its id; rollbackTimeline and RollbackTimelineInput removed.
  timestamp: 2026-12-10T19:32:10.961724+00:00
position_column: done
position_ordinal: ffffffffffca80
title: 'step 5: the model cannot roll back to the baseline; snapshots list gives the baseline as an item with its own id'
---
From ACPAgent lane E2 on step5-old-surface c3800b0e: rollback snapshot is .graphQL only; rollbackSnapshot(input:{id}) takes an opaque snapshot id and the baseline (index 0) has none; rollbackTimeline is a root field, not of the group, so sah cannot select it. Before step 5 the model had tools.snapshots.rollback({index:0}). Lead's decision: not intended; snapshots { list } gives the baseline as an item (kind baseline) with its own opaque id, so rollbackSnapshot(input:{id}) reaches it. One form for a model and a person. On the step5 branch, merged with main. #step5 #snapshots #graphql