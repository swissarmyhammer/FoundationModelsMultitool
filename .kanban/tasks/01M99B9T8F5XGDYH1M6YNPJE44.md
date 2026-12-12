---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99c0pcsbrcb7gtv4vjxxzht
  text: |-
    ### The shared Trash form is settled (2026-12-07)
    Extras `docs/SHARED-SURFACES.md` now has the three points of Multitool: `trashID: ULID`, each trash a new record, restore by `trashID` when the same id is trashed more than one time, the time from an `at:` of the host (no clock in tests), the old index clamped to the end. Marketplaces builds against the same text. A restore of a name that is live again refuses with a coded duplicate error.
  timestamp: 2026-12-07T23:04:27.289510+00:00
- actor: claude-code
  id: 01m99c9j9ssdhwfz9mwvqfbdr9
  text: |-
    ### The shared surface (Extras main feebbb0 and 11a0953, docs/SHARED-SURFACES.md)
    - `NounAliasTable.makeCatalog(singular:plural:trash: true)` gives `trash` (aliases remove, delete, rm, del), `restore` (untrash, putBack), `empty trash` and the root fields. Change no table by hand.
    - `emptyTrash(ids: [ID!], layer: String): EmptyTrashPayload!`; each item gets `trashID: ID` and `trashedAt: String`, null when live.
    - Tags: the shared `CatalogTags` and `CatalogItemFacts` with `TagKey`, in place of the exact-text compare of tag/untag mcp server.
    - The `filter` of the list is on card "The mcpServers list takes the shared filter" (lane E).
  timestamp: 2026-12-07T23:09:18.009589+00:00
- actor: claude-code
  id: 01m99cksy0bz4025k6r5ygw1xq
  text: |-
    ### Tags of a settings noun (Extras main 05b4bc1 and after, docs/SHARED-SURFACES.md, section Tags)
    - MCP servers are a list that the user can write: `tags` stay in the entry itself, one write with its other fields (as `updateMCPServer` with addTags/removeTags does now). No facts file for these entries.
    - An entry of a list that the user cannot write keeps its tags and `enabled` in the facts file of the host (`factsFile: URL?`), watched with the one `FolderWatcher` of the host; a rename moves the facts entry (`CatalogItemFacts.rename(_:to:)`). Check if any MCP server list is not writable by the user (e.g. servers of a plugin or a marketplace); if so, those use the facts file.
    - Compare with `TagKey`. A tag in both lists gives the shared `TagEditError` with the code `INVALID_TAGS`, in place of `MCPServerRegistryError.tagsInBothLists` → INVALID_MCP_SERVER (a break for ACPAgent and TestudoApp: send the lines).
    - The shared table gives `tag` with the aliases `tags`, `label`, `unlabel` (untag).
  timestamp: 2026-12-07T23:14:53.504078+00:00
- actor: claude-code
  id: 01m99e60n9vqnvp9h2mprpppv1
  text: |-
    ### Names for a settings noun (Extras docs/SHARED-SURFACES.md 4e9adf4)
    - `isReadOnly: Bool` on a settings storage.
    - `CatalogItemFacts.rename(_:to:keepingOld:)`.
    - A host with no Trash: `Trash.unavailableCode(nouns:)` and `Trash.noTrashMessage`.
    - `TrashedItem.trashID` is a `String` (not a ULID type).
    - The ONE Trash order: the trash id descending, `Trash.isNewer(_:than:)`.
    - The tag error codes: the constants `CatalogTags.Code.*`.
    - Order on Extras main: the Trash stores first, then the tags, then the column. Start this lane when the Trash stores are on Extras main.
  timestamp: 2026-12-07T23:42:18.793212+00:00
- actor: claude-code
  id: 01m99eh8kbmr1bj6mkgjykx8ex
  text: |-
    ### The Trash is not in the search index (Extras 201f780, answer 11)
    - Give only LIVE items to the search index.
    - `list mcp servers` with `filter: "is:trashed"` is the one way to see the Trash.
    - `search mcp servers` with a query that names `trashed` gives ONE corrective from the registry: `Trash.searchCorrective(nouns:)`. Test it.
  timestamp: 2026-12-07T23:48:27.371962+00:00
- actor: claude-code
  id: 01m99jnt4rfypjqgn2s60f4t9q
  text: |-
    ### The Trash stores are on Extras main 59ceb67 (add only)
    - `TrashedItem<Item>` (each trash a new record, `trashID: String`), `TrashStorage<Item>` with `save(live: [Item]?, trash:)`, `TrashList<Item>` (`init(live:records:id:)`, `trash(id:at:)` with the host's time, `restore(id:trashID:)` at the clamped old index, `empty(ids:)`, one `TrashError`), `Trash.unavailableCode(nouns:)`, `Trash.noTrashMessage`.
    - Also in 59ceb67: `DotfolderStack` refuses a relative path with a `.` or an empty part (check Multitool's uses at the pin move).
    - Still to come on Extras main: the catalog Trash column (K1) and the tags. This lane can start when lane C (the pin move) is on Multitool main; it pins 59ceb67 or later.
  timestamp: 2026-12-08T01:00:50.712885+00:00
- actor: claude-code
  id: 01m99mnjssnmnxce1h5j70ptcr
  text: |-
    ### The shared tags are on Extras main 4b2f916
    `CatalogItemFacts` (with `rename(_:to:keepingOld:)`), `ItemFacts`, `CatalogTags` (`edit`, `effective`, `fileTags`), `CatalogTags.Code.*`, `TagEditError` (`INVALID_TAGS`), the column `.tags` (required only when a noun states it), `label`/`unlabel`, alias `tag`, all compared by `TagKey`. Still to come: the catalog Trash column (K1). This lane pins 4b2f916 or later; it starts after lane C (the pin move, ac8e6e5) is on Multitool main.
  timestamp: 2026-12-08T01:35:40.345760+00:00
- actor: claude-code
  id: 01m9bacp9y4vhbs2nne7gkvgs5
  text: 'From step 3a (2026-12-08): the group check says "The field remove of the group mcpServers (Mutation.removeMCPServer) does not give one MCPServer." `removeMCPServer` gives `RemoveMCPServerPayload`. When `remove` becomes `trash` on this card, the mutation gives the one MCPServer (nullable, as a catalog mutation result). That is a break: send it to ACPAgent and TestudoApp. Remove the named known issue of card 01M9B5X1D5DZMNG7END1EZ7EQN then.'
  timestamp: 2026-12-08T17:14:32.126521+00:00
- actor: claude-code
  id: 01m9c060jmv17wfq2hwcmwxas6
  text: 'Closed. The facts file and `isReadOnly` (rule s3) are NOT NEEDED TODAY (coordinator, 2026-12-08): no host has an MCP server list that the user cannot write, so nothing is built for a case that does not exist. docs/GUIDE.md keeps its one sentence about this. The Trash search corrective goes to its own help card.'
  timestamp: 2026-12-08T23:35:21.940185+00:00
position_column: done
position_ordinal: ffffffffeb80
title: The Trash of an MCP server, in the settings form of Extras
---
A lane after the six present lanes (coordinator, 2026-12-07). The source is `docs/SHARED-SURFACES.md` of FoundationModelsExtras (main 4a10b6c and later): read it first, and write against its text.

The settings form: `TrashedItem<Item>` and `TrashStorage<Item>` (from Marketplaces): a trashed list beside the live list in the host's storage. A host with no Trash refuses. `empty trash` empties its own noun only and takes `ids` (none = each). `restore` takes `id` and `trashID`.

- [ ] `trash mcp server` (aliases remove, delete, rm, del), `restore mcp server`, `empty trash`, the list filter `is:trashed`, in the tool and in the endpoint, with the shared conformance.
- [ ] `MCPServerStorage` gets the trashed list through `TrashStorage`; a storage with no Trash refuses with a coded error.
- [ ] Also from SHARED-SURFACES.md: the tags of an MCP server through `CatalogItemFacts`, `CatalogTags` and the column `.tags`; `show` with no id from the shared tool code (the own form of `show mcp server` goes).
- [ ] The lines that break in ACPAgent and TestudoApp, to the coordinator. #mcp #tool-consistency