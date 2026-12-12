---
comments:
- actor: wballard
  id: 01m9exem1axq00fwf1t2t899pt
  text: 'Done on main 13858cc8 (full run 5279 tests; review PASS after four rounds). The git capability has NO write op (git.md Decision 2; checked by the reviewer), so no git op of ours can change a denied file; a test runs every verb and checks the file and .git/index bytes. Reads: a denied path as an argument is refused (PATH_DENIED on the endpoint); lists, renames and patches leave denied files out. withGit, GitCapability and GitGraph require deniedPaths:. A model can still run git through tools.shell (the user''s known limit).'
  timestamp: 2026-12-10T02:45:21.578153+00:00
position_column: done
position_ordinal: ffffffffffa480
title: The git capability takes the same deniedPaths (security, ACPAgent hotfix 3)
---
ACPAgent: a repo at ~ (dotfiles) holds the agent's home, so a model's git checkout/restore/rm/add/stash/reset/clean through our git capability could reset or delete the secrets record and its first-use mark. The git guard gets .none today (c49e254d).
- [ ] withGit (and the git capability's init) takes a REQUIRED deniedPaths: FilesDeniedPaths (no default), the same value type as files.
- [ ] Every git op that WRITES the work tree or the index refuses with PATH_DENIED when it would touch a denied path: checkout/restore of paths or of a whole tree (a pathspec of . or a branch switch that changes a denied file), rm, add, mv, stash (push/pop/apply), reset --hard, clean, merge/rebase/cherry-pick/revert that change a denied file, apply/patch. Decide per op: refuse the whole op, or leave the denied path out and say so.
- [ ] Reads (diff, show, blame, log -p, cat-file) of a denied path give nothing or a refusal, as files' diffs do.
- [ ] Symlinks, '..' and the case rule resolved, as in the files guard (reuse it).
- [ ] Tests for each op; a named break for ACPAgent's withGit site. #security #git