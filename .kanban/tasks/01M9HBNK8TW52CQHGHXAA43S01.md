---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9hg89gb87yhkncbn62jhcr7
  text: |-
    ### review — clean
    - evidence: main 4652db8a (5586 passed, 1 known issue); independent security review PASS on the fourth pass; the last change is one test
    - a direct field argument and computed/escaped key forms are redacted or hidden; a field check refuses (SECRET_VALUE_REFUSED) when redaction changes a non-person's arguments
    - limits: a name a snippet builds at run time is not found in the snippet text (inner call arguments are still redacted); no test guards the name search against becoming quadratic (memberChain, hasNameOfTwoWords)
  timestamp: 2026-12-11T02:52:25.995417+00:00
position_column: done
position_ordinal: ffffffffffdd80
title: 'SECURITY: main''s secret redaction misses a direct field argument and key forms in a snippet'
---
Found while porting the redaction to the app line (^rvcqyr5), which is closed there (unknownfacts-app d8bf0a02).

- [ ] main does not redact a secret given as a direct field argument with no input object.
- [ ] main does not redact key forms such as ["header_secrets"]: in a snippet.
- [ ] Red tests first; compare with the app branch's version, which hides every text it cannot read that a door refuses for its name. #security #mcp