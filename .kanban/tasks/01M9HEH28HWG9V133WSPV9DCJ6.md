---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9hjxvrprmsh2wgpefcsqs53
  text: |-
    ### note: Extras will own the limits (not on its main yet; third security review first)
    - Extras' set: 15,000 tokens with comments; 1 MiB bytes; selection depth 30 (each fragment a level); value depth 10 for literals and variables; at most 100 errors; also refused: over 100,000 expanded fields and values, over 100 wrong names or 1,024 bytes of them, large variables read many times, 3 nested introspection lists. Public type GraphQLDocumentRefusal (code DOCUMENT_TOO_LARGE).
    - when it lands: remove our definition (not kept beside it); our type of the same name goes; check that our sessions documents stay under the expanded count.
  timestamp: 2026-12-11T03:39:09.974311+00:00
- actor: wballard
  id: 01m9hr4h0hqtqn51rp1t4a0z5s
  text: 'Done: main 9fb9d873 plus aac779db (zero byte), unknownfacts-app a1f323a2. Limits: 15000 tokens, selection depth 30 (measured), value depth 10; DOCUMENT_LIMIT. Older findings are on ^hqbtdzt; Extras will own the limits.'
  timestamp: 2026-12-11T05:10:11.217144+00:00
position_column: done
position_ordinal: ffffffffffe380
title: 'SECURITY: a model''s deeply nested GraphQL document crashes the host before any check; limit it before every parse'
---
From ACPAgent. InnerCallCheck.swift:156 computes the facts before the host check; graphQLFacts calls parse(source:) (:280) with no limit, so await tools.graphql("{a".repeat(1000) + "}".repeat(1000)) in runCode overflows the stack and kills the process.

ACPAgent's limits, with their measurements: 15,000 tokens counting comments (100,000 comments overflow on release); selection depth 100 (the parser overflows at 140-166 in debug); value nesting 10 (the engine's validate is exponential: depth 22 = 32 s).

- [ ] Every path that parses a model's document applies the limits BEFORE any parse, and refuses with a coded error.
- [ ] Red tests for each limit at each door.
- [ ] unknownfacts-app first, then main, then step-5. #security #graphql #crash