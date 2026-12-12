---
comments:
- actor: claude-code
  id: 01m9ngze3tsqq3t5hns1qpr094
  text: 'Closed (2026-12-12), OBSOLETE: the secret-value mechanisms (ModelSecretValueCheck, SecretArgumentPaths, SecretNameReadings, JSONTextCheck) were removed by the user''s decision ("Remove it") in 3e76b7c3; nothing recurses any more.'
  timestamp: 2026-12-12T16:22:02.106543+00:00
position_column: done
position_ordinal: ffffffffffff9580
title: 'SECURITY: the secret check of nested JSON-in-a-string recurses with no total bound'
---
From ^k8265b2 and ^pv9dcj6 (older; by reading, not reproduced).
- [ ] ModelSecretValueCheck.givesSecretValue(toolArguments:) and documentTexts(in:) call themselves once per layer of JSON-in-a-string with no total bound; a text of some MB could overflow the stack.
- [ ] Four decoders of model-influenced text have no depth check: Extras ParameterReader.jsonObject, AskQuestion requestedSchema, ArgumentMarshaler.jsonContainer, OperationVerbTool.output.
- [ ] Extras GraphQLArguments has the zero-byte crash on a direct graphql call, and should set variablesError for a duplicate key (Extras). #security #mcp