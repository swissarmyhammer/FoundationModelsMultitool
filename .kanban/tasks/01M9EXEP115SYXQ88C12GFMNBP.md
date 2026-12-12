---
comments:
- actor: wballard
  id: 01m9f1cm9nh49znzgm6vmfscng
  text: 'Done on main a7a795e6 (be95fded): the files schema names PATH_DENIED in 19 places, beside PATH_REFUSED; golden updated.'
  timestamp: 2026-12-10T03:54:10.613800+00:00
position_column: done
position_ordinal: ffffffffffa780
title: The files endpoint schema text names PATH_REFUSED but not PATH_DENIED
---
From the git denied-paths review (13858cc8): the files GraphQL schema descriptions still list PATH_REFUSED only; add PATH_DENIED where a path can be denied. Update the files golden. #files #docs