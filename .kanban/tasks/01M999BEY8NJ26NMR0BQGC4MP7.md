---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffff8480
title: A range of a host exclude pattern holds one letter and not another letter with the same case folding
---
From box GlobEngine.swift:915 of card 01M96RS7X5DPXZJSSFCP0JMSGX. Main has the same fault, so it is older than that card.

The range of a host pattern compares the first scalar of a character as written and of its lower and upper case. A volume that does not see letter case finds more names equal: for example U+017F (long s) and `s`, and U+212A (Kelvin sign) and `k`. Evidence: the host pattern `/[ž-ƀ]x` (U+017E to U+0180) excludes the name `ſx` (U+017F), and it does not exclude `sx`. The volume finds the two names equal, so a file whose disk name is `sx` is shown by glob, grep and files, while one of its spellings is excluded. The negated range `/[!ž-ƀ]x` gives the two opposite results.

- [ ] Decide the rule: a range holds a character when it holds any spelling that the volume finds equal (the full case folding), so the exclude wins.
- [ ] Tests for U+017F/s and U+212A/k, also with a negated range, on a volume that does not see letter case (a declared condition).
- [ ] The guide says the rule. #files #bug