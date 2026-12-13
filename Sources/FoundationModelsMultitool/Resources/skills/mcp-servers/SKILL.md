---
name: mcp-servers
description: Manage the MCP servers of this Mac with the `mcpServers` tool. Use when the user asks to list, find, add, change, trash, restore, turn on, turn off, reconnect or tag an MCP server, when a server needs a secret such as a token, or when the tools of a server are missing or fail to connect.
license: MIT OR Apache-2.0
compatibility: Requires the `mcpServers` tool of FoundationModelsMultitool (a top-level tool, and `tools.mcpServers` in `runCode`).
metadata:
  author: swissarmyhammer
  version: "1.0.0"
---

# MCP servers

An MCP server gives a session more tools. A server is a program on this Mac (a `command`) or a remote endpoint (a `url`). Its name is the noun of its tools: the server `github` gives `tools.github.<verb>` in `runCode`. Use `searchTools` to find the tools of a server, and call them in `runCode`.

## The operations

| Task | Call |
|---|---|
| List the servers | `{"op": "list mcp servers"}` |
| List the servers with a tag | `{"op": "list mcp servers", "filter": "#work"}` |
| Show one server and its connections | `{"op": "show mcp server", "id": "github"}` |
| Find a server | `{"op": "search mcp servers", "query": "github"}` |
| Add a program | `{"op": "add mcp server", "id": "github", "command": "/opt/homebrew/bin/github-mcp", "env": ["GITHUB_TOKEN=keychain:mcp.github.token"]}` |
| Add a remote server | `{"op": "add mcp server", "id": "linear", "url": "https://mcp.linear.app/mcp"}` |
| Add a remote server with a token | `{"op": "add mcp server", "id": "linear", "url": "https://mcp.linear.app/mcp", "headers": ["Authorization=keychain:mcp.linear.token"]}` |
| Change a server | `{"op": "edit mcp server", "id": "github", "args": ["--read-only"]}` |
| Turn a server off or on | `{"op": "disable mcp server", "id": "github"}`, `{"op": "enable mcp server", "id": "github"}` |
| Connect a faulted server again | `{"op": "enable mcp server", "id": "github"}` |
| Tag a server | `{"op": "tag mcp server", "id": "github", "tags": ["work"]}` |
| Remove a tag | `{"op": "untag mcp server", "id": "github", "tags": ["work"]}` |
| Move a server to the Trash | `{"op": "trash mcp server", "id": "github"}` |
| See the Trash | `{"op": "list mcp servers", "filter": "is:trashed"}` |
| Put a server back | `{"op": "restore mcp server", "id": "github"}` |
| Delete the Trash for good | `{"op": "empty trash"}`, or `{"op": "empty trash", "ids": ["github"]}` |
| Find a broken setting | `{"op": "list diagnostics"}` |

- The key is `id`: the name of the server. `name` is an alias of `id`.
- `server` is another name of the noun: `add server` is `add mcp server`. `find` is an alias of `search`, and `remove`, `delete`, `rm` and `del` are aliases of `trash`.
- A list and a search give pages of the standard size of the tools; a `limit` (tool) or a `first` (endpoint) asks for another size, with no maximum, and a size below 1 gives `INVALID_PAGE_SIZE`. When more servers exist, the last line gives a `cursor`: call again with it.
- `filter` keeps only the servers that match a query, in the syntax of `search mcp servers`: `#work`, `transport:http`, `is:enabled`, `not:enabled`. The list keeps the stored order of the live servers; `is:trashed` gives the Trash, the newest first. Give the same `filter` with each `cursor`: a cursor of another filter is `INVALID_CURSOR`.

## The rules

- The user approves each server that you add, and each new `command`, `args` or `url`. A decline changes nothing. Do not try again unless the user asks.
- Never put a secret in a field, and never ask the user to type a secret in this conversation. A secret is the name of an item of the Keychain, written `keychain:<name>`, in `env` or in `headers`. The user adds the item in the app or in Keychain Access and tells you its name; if no item exists yet, add the server without the secret and ask the user to add the item.
- `env` holds each variable as `NAME=value`. A given `env` replaces the whole old env.
- A change between `command` and `url` removes the old settings, with no undo.
- `trash mcp server` moves the server and its settings to the Trash, and deletes nothing. `restore mcp server` puts it back at its old place; give `trashID` when the Trash has more than one record of the name. A restore of a name that a live server has is refused. To keep a server in the list, use `disable mcp server`. A trash disconnects the server in each session that runs now, as a disable does: a call of one of its tools is then refused with `MCP_SERVER_TRASHED`; do not call it again, and ask the user to restore the server. A restore connects the server again only when it is on. A new server with the name of a trashed server does not connect in a session that runs now.
- `empty trash` deletes the records of the Trash for good, with no undo: a name selects each record of that server, and a trash id selects one record. Do it only when the user asks.

## The connections

- Each session connects its own servers. `show mcp server` gives one line for each session that has the server: `connecting`, `ready`, `disconnected`, or `faulted` with the reason.
- `enabled` true connects a server, and false disconnects it. `enable mcp server` on a server that is on writes nothing, but it starts a new connect in each session where the connection faulted or disconnected. Use it after the user fixed the cause, for example a new token.
- A server that is off gives no tools to any session. `disable mcp server` disconnects the server in each session that runs now, and its tools go away at the next message. A call of one of its tools before that is refused with `MCP_SERVER_DISABLED`: do not call it again, and ask the user to turn the server on. An edit of the url, the headers, the command, the args, the env or a secret of a server gives its new settings to each session that runs now: a server that is on connects again with them. When a session cannot use the new settings, it disconnects the server, and a call of one of its tools is refused with `MCP_SERVER_EDITED`: do not call it again in this session; a new session has the server.
