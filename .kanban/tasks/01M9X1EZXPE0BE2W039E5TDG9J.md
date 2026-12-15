---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffffae80
title: 'graphql: a document short of its last closing brace runs with the closers added; an unmended parse error names the bracket counts'
---
Models often drop the last `}` of a long mutation. The parser says only "Expected Name, found <EOF>" (GRAPHQL_PARSE_FAILED), so the model cuts its text again and again (bench default3, django-13447, session 01M9WZPEX1P2W5RGPXRXNHKWGE: 43 parse failures, a loop of ~60 calls).

Fix (forgiving): `UnclosedBrackets` scans the text once (strings, block strings with `\"""`, escapes and comments skipped). When the door's parse fails and the closers of the open brackets added at the end pass the door, the run takes that text, and extensions.warnings gets UNCLOSED_BRACKETS_CLOSED naming the closers. Otherwise the parse error starts with e.g. "The document opens 4 `{` and closes 3: add 1 `}` at the end." Nothing parses before the door (deep-nesting guard). Both the model tool / tools.graphql (UnifiedGraphQLTool.closingBrackets) and ComposedGraphQLSchema.execute (admittedClosingBrackets).

Tests: UnclosedBracketsTests, UnifiedGraphQLToolTests "Unclosed brackets". #bug