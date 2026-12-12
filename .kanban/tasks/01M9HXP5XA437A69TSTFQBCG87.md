---
comments:
- actor: claude-code
  id: 01m9n25dckfybqn1rrsf45msp9
  text: 'Closed by the sweep (2026-12-12), OBSOLETE on main: the interim refusals (ID as a number, single value at a list) exist only in 558e1953 on the app branches, not on main; main took the gate-coerced values with Extras c2d9f075 (GraphQLEffectiveArguments). The app line gets no new work.'
  timestamp: 2026-12-12T12:03:09.331042+00:00
position_column: done
position_ordinal: fffffffffff780
title: 'INTERIM refusals: an ID as a number and a single value at a list go when the gate gives rules the coerced values'
---
The coordinator's decision (2026-12-11): until a rule gets the COERCED values, we refuse an ID written as a number and a single value at a list position (and a variable inside a custom-scalar literal). When the app line takes Extras gate-defaults-app (and main takes c4841c74), say whether these two refusals of valid forms can go, and remove them. #graphql #rules #extras