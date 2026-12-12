---
assignees:
- claude-code
position_column: done
position_ordinal: ffffffffffff9f80
title: 'Graph inits build no schema: name hints held in a static let per capability (files, git, environment, snapshots)'
---
From ACPAgent card 68jh0c1 (via coordinator): FilesGraph/GitGraph/EnvironmentGraph/SnapshotsGraph inits call describedNameHints() per instance, which runs buildSchema(source:) and GraphQLSwift never frees the types (one per session; Snapshots also once per agent via SnapshotSessionKeys.makeEndpoint). Sessions and MCPServers already hold `static let endpointNameHints`. Fix: same static let beside builtSchema for the four; inits read it. Test: 100 Graph inits of each kind make zero new schemas (count GraphQLSchema builds or assert identical hints object / a build counter). Later: pin the Extras shared-schema helper when its id arrives, send commit id to ACPAgent and coordinator.