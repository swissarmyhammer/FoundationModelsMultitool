---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h601mex3dr6bkvdsaw3rc8
  text: |-
    ### review — clean
    - evidence: main 69eb8ce1 (5511 passed); unknownfacts-app 1111bd4e; step5-old-surface 31c2b57a (5453 passed; pins Extras 736ffe64, MetadataRegistry c3172f0b, CodeContext 1e311fbd)
    - the folder hook runs first and for every call with a session; the step-5 merge kept main's checks
    - open, sent to the coordinator: delete/rm aliases run trash with no delete fact; a made-up name can run a changing verb (untrash runs trash); the step-5 snapshot tests rebuild a removed verb
  timestamp: 2026-12-10T23:53:10.030472+00:00
position_column: done
position_ordinal: ffffffffffd580
title: 'step 5: merge main, and the composed endpoint checks the folder before the rules'
---
From ACPAgent on step5-old-surface f47c0b76: ComposedGraphQLEndpoint runs the rule check before the folder check, so a viewer with no access to a session's folder gets RULE_DENIED with rule ids instead of NOT_FOUND (nothing runs, but it tells that the session exists and which rules it has).

- [ ] The order is folder, then scope, caller, rules. Test: a viewer with no access to the folder gets NOT_FOUND and no rule id, also when a rule would deny. Check whether main has the same order; if yes, fix it on main (and say whether the app line has it).
- [ ] Merge origin/main into step5-old-surface (it needs the security fixes before the release). Expected conflict: the ListSessions @Operation block (keep the new parameters, exposure .graphQL).
- [ ] Send ACPAgent the new step-5 head.
- [ ] Can take ^a419ta8 (CHECKPOINT kind name; remove root checkpoints/checkpoint) in the same lane. #security #step5 #graphql