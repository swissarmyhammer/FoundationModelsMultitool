---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9p4qeazr98607t1jzve9n8k
  text: 'Pinned Extras 5a7855e (Package.resolved; Package.swift tracks main). GroupNameHints and BuiltGroupSDL (static per-group SDL, read only) use GraphQLSharedSchema.schema(forSource:); ComposedSchemaParts keeps buildSchema (installs resolvers). Full remote run: 5146 tests, 404 suites, green. No timeLimit was raised for build cost (all unit limits are the 1 minute floor). 30 concurrent SessionsTool inits: 25 ms cold, 1.6 ms warm (3 rounds). IntegrationTests/Package.resolved is untracked, not changed.'
  timestamp: 2026-12-12T22:07:11.711058+00:00
position_column: done
position_ordinal: ffffffffffffa180
title: 'Pin Extras 5a7855e: group SDL builds go through GraphQLSharedSchema; OperationTool table cache'
---
Extras main 5a7855e has GraphQLSharedSchema.schema(forSource:) (one schema per distinct SDL per process; read only; static/per-definition sources only) and 178b5e3 OperationTableCache (closes t3zpp2g). Pin Extras (Package.swift, Package.resolved, IntegrationTests alignment), make GroupNameHints use GraphQLSharedSchema.schema(forSource:) instead of buildSchema(source:) (keep the static let holders and the schemaBuildCount test, adjusted), keep our own composed-schema cache keyed by group identity (merged SDL may be run-time data), check other buildSchema(source:) calls in Sources for static/per-definition sources. Then confirm SessionsGraphShareTests need no raised limit. Close t3zpp2g. Send id to ACPAgent and coordinator.