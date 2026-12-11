# Guide

The capabilities, background runs, discovery and operation tools of FoundationModelsMultitool. The [README](../README.md) is the short start.

## Capabilities

Six capabilities ship with the package, each a set of ordinary `Tool`s you
add to a catalog like any other: **files** (read, edit, patch, search),
**shell** (`execute`, which runs a command with `/bin/sh -c`, plus its
history verbs), **web** (search the
web and fetch a page), **git** (read the status, the history, and a semantic
diff of a repository), **environment** (read the environment variables, the
operating system, and the date and time), and **MCP** (attach a stdio or HTTP
server and register its catalog under a noun).

There is no command sandbox. Each shell command runs with `/bin/sh -c`, with
the rights of the user that runs the host process. A snippet gets only the
tools that you gave it. The guarantees and the escape hatches are in
[`docs/SECURITY.md`](SECURITY.md). Read that before you mount the shell
capability or the web capability.

A GraphQL document is strict (Extras `docs/SHARED-SURFACES.md`, "GraphQL is
strict"). Each field, argument and input field of each endpoint and of the one
composed endpoint `sah` has one name. No endpoint rewrites a document. A wrong
name, for example `listSessions` for `sessions` or `sessions { delete }` for
`sessions { trash }`, fails validation with the code
`GRAPHQL_VALIDATION_FAILED`. The `message` of the error is for a person, and
`extensions.correction` is for a model: it names the wrong name, the near real
names, and the list of the real names of its position. A response has no
`extensions.rewrites`. The other names in this guide (the aliases of a verb,
of a parameter and of a noun) are names of the tools and of `tools.*` in a
snippet only.

### Modes

Each `MultiTool.Builder` has a tool mode: the `ToolMode` of
FoundationModelsExtras. The host gives the mode one time, when it makes the
builder:

```swift
let builder = MultiTool.Builder(mode: .sandboxed)
```

The `mode` argument of `init(mode:sandboxProbe:)` has no default value. Each
host must give the mode.

| Mode | Capabilities |
|---|---|
| `open` | All capabilities: files, shell, git, snapshots, web, environment, MCP servers over stdio and over HTTP, sessions, and operation tools. |
| `sandboxed` | Files, git, snapshots, web, environment, MCP servers over HTTP (or in memory), sessions, and operation tools. There is no shell and no MCP server over stdio, because the App Sandbox does not let a process start a child process. |

These are the rules of the modes:

- `buildRegistry()` and `build()` (and `rebuildRegistry()`) call
  `ToolMode.validate(probe:)` of FoundationModelsExtras first. In a process
  in the App Sandbox, `open` mode throws `ToolModeError.openModeInSandbox`.
  Thus the mistake shows when the host makes the registry, and not at the
  first tool call. The `sandboxProbe` argument of the builder is
  `SandboxProbe.live` by default, which reads the current process. A test
  gives `SandboxProbe.fixed(_:)`.
- In `sandboxed` mode, a builder with `withShell`, or with an MCP server that
  connected over a `StdioServerProcess`, makes `buildRegistry()` throw a
  `MultiToolBuilderError` with the kind `.notAvailable(mode: .sandboxed)`.
  The error names the noun of the capability. Its message gives the fix for
  that capability: remove the shell, or connect the MCP server over HTTP. The
  other fix is `open` mode. The builder does not skip the capability silently,
  because such a registration is a bug of the host.
- A `StdioServerProcess` made with `mode: .sandboxed` starts no process. Its
  `respawn()` throws `StdioServerProcessError.notAvailable(mode:)`. This is
  the second guard.
- The git capability of this package is read-only and does not push. In
  `sandboxed` mode, a host that pushes a repository cannot push over SSH. A
  push over HTTPS with a token works (D101).

### Files

The files capability is off by default. Call
`withFiles(root:deniedPaths:folderWatch:)` on the builder to mount it. The capability adds ten verbs under `tools.files`:
`read`, `write`, `makeDirectory`, `removeDirectory`, `delete`, `edit`,
`patch`, `list`, `glob`, and `grep`. Each path stays in `root` (and in the `additionalRoots` that you
give).

The `deniedPaths` argument is necessary, and it has no default. It names the
paths that the capability refuses (`FilesDeniedPaths`); give `.none` when the
capability can use each path in its roots. The rules of denied paths are
below.

The `folderWatch` argument is necessary, and it has no default. It tells the
`files` GraphQL endpoint how to watch `root` for its change feed:

- `.watcher(folderWatcher)` watches `root` with the `FolderWatcher` that you
  give. The type is in the `FolderWatch` package: add its product
  `FolderWatch` to your target, and write `import FolderWatch`. Give the ONE
  `FolderWatcher` of your app process, the same watcher that you give to the
  Router and to your other packages. Each watcher has its own FSEvents stream,
  and the system can refuse a stream when a process has too many. The package
  makes no watcher of its own.
- `.none` starts no watch of the disk. The change feed then gives only the
  changes that the verbs and the mutations of the session make.

```swift
import FolderWatch

let folderWatcher = FolderWatcher()  // the one watcher of the app process
let builder = MultiTool.Builder(mode: .open)
    .withFiles(root: workspaceURL, deniedPaths: .none, folderWatch: .watcher(folderWatcher))
```

Give `excludePatterns` to hide files from the search verbs. The patterns use
the gitignore syntax, and they are relative to `root`:

```swift
let builder = MultiTool.Builder(mode: .open)
    .withFiles(
        root: workspaceURL, excludePatterns: [".acp-agent/", "*.log", "!keep.log"],
        deniedPaths: .none, folderWatch: .watcher(folderWatcher))
```

These are the rules of the option:

- `tools.files.glob` and `tools.files.grep` skip each file that the patterns
  exclude when they walk a folder tree, the same as a file that `.gitignore`
  ignores. A folder pattern (`dir/`), a negated pattern (`!`), an anchored
  pattern (`/name`), and the wildcards `*`, `?`, `[...]`, and `**` work as in
  gitignore. The match is not sensitive to case, and it obeys the rule of a
  macOS volume with no letter case: a file is excluded when ONE spelling of its
  path matches. A spelling is each name with the same canonical caseless form
  of Unicode (the canonical decomposition, the full case folding, and the
  canonical decomposition again). Thus `[ž-ƀ]x` (U+017E to U+0180) holds
  U+017F (`ſ`) and excludes `ſx`, `sx` and `Sx`, and `[℀-⅏]x` holds the Kelvin
  sign and excludes `kx`. A range compares the raw scalars of its two ends. `*`
  and `?` work on the caseless form, thus `*` before a mark such as U+09C7 is
  a wildcard. The patterns are never less strict than the comparison of the
  characters as written: a negated class matches a character that this
  comparison finds outside the class, or a part of a name with no spelling in
  the class. A negated pattern (`!`) puts a file back, thus it uses only the
  comparison of the characters as written, and a spelling never puts back a
  file.
- A call with an explicit path does not change: a read, a write, an edit, a
  patch, or a grep of one file can still get to an excluded file.
- The patterns stay on when a call sets `respectGitIgnore` to `false`. The
  model sets that argument, but the patterns are the rule of the host, and
  the model must not turn them off.
- The package has no default pattern. The host names its own folders (for
  example, the ACP agent gives `.acp-agent/` to hide its transcripts).

Give `deniedPaths` to keep paths away from the model. An exclude pattern only
hides a file from a search walk; a denied path is refused for each call. For
example, the ACP agent keeps the addresses of its Keychain secrets in
`secrets/addresses.json` in its local home, and the model must not read or
write that file:

```swift
let builder = MultiTool.Builder(mode: .open)
    .withFiles(
        root: workspaceURL,
        deniedPaths: FilesDeniedPaths([agentHome.appendingPathComponent("secrets/addresses.json")]),
        folderWatch: .watcher(folderWatcher))
```

These are the rules of denied paths:

- A denied path is a file or a folder. The guard refuses the path itself and
  each path below a denied folder, for each verb: `read`, `write`, `edit`,
  `patch` (each path of an update, an add, a delete, and the two ends of a
  move), `delete`, `makeDirectory`, `removeDirectory`, `list`, `glob` and
  `grep` of an explicit path, and `trash file` of the `files` tool. The
  correction of a verb starts with "The host denies this path to the session".
- `removeDirectory` and `trash file` also refuse a folder that holds a denied
  path, because the removal of the folder removes the denied path too.
- The guard resolves symbolic links and `..` before the check. A symlink in
  the root that points at a denied path, or at a folder that holds one, is
  refused, whether `allowSymlinks` is on or off.
- The check compares by the rule of a volume with no letter case, the same
  rule as the exclude patterns: each spelling of a denied path (for example
  `SECRETS/Addresses.JSON`) is refused. On a volume with case-sensitive names
  this refuses more names, and never fewer.
- A path next to a denied path is open: `secrets/addresses.json.bak` beside a
  denied `secrets/addresses.json`, and the folder `secrets` that holds it.
- `list` and the tree of the endpoint do not show a denied path, the same as
  an excluded path.
- `glob` and `grep` skip each file in a denied path when they walk a folder
  tree. They name each denied path that holds a skipped file one time, in
  `skipped.files`, with the reason `denied`. Thus a file in a denied folder is
  never named, only the folder.
- The `files` endpoint refuses a denied path with `PATH_DENIED`. `Query.diffs`
  gives no diff of a denied file, and the change feed gives no change of one.
- A denied path does not have to exist. The guard resolves the paths again at
  each call, so a file that the host makes later is denied too.
- Give absolute file URLs. A URL with an explicit base
  (`URL(fileURLWithPath:relativeTo:)`) resolves against that base. A relative
  path with no base (`URL(string:)`), or with the folder of the process as its
  base (`URL(fileURLWithPath:)` of a relative path), names a path relative to
  `root`, the same as a relative path of a call.
- The denied paths guard the files capability, and the git capability when
  you give them to `withGit(root:deniedPaths:)` too (see the git rules below).
  `tools.shell` and `runCode` do not read them.

`FilesCapability(root:excludePatterns:deniedPaths:folderWatch:)` takes the same
options.

The capability also gives the `files` GraphQL endpoint to the clients of the
host. The endpoint does the same work as the verbs, over the same root, the
same path guard and the same change journal:

| Field | The verb that does the work |
|---|---|
| `Query.files` | none: one page of one level of the tree, or of each level below a folder with `under:` |
| `Query.file` | `read` |
| `Query.search` | `search files` of the `files` tool |
| `Query.diffs` | none |
| `Query.diff` | none |
| `Mutation.addFile` | `write` |
| `Mutation.updateFile` | `edit` |
| `Mutation.removeFile` | `delete` |
| `Mutation.trashFile` | `trash file` of the `files` tool |
| `Mutation.patchFiles` | `patch` |
| `Mutation.addFolder` | `makeDirectory` |
| `Mutation.removeFolder` | `removeDirectory` |
| `Query.glob` | `glob` |
| `Query.grep` | `grep` |
| `Query.cursor` | none: the place of the newest change |
| `Subscription.changes` | none |

- A client that follows the files does three steps. First it queries `cursor`,
  then it queries the files in a second request, then it subscribes to
  `changes(after:)` with that cursor. One request with both is not safe, because
  the fields of one query are resolved at the same time. A change can come that
  the state already has, thus the client reads the file of each change again.
- The change log is `KeyedChangeLog` of Extras, keyed by path. It keeps the
  newest change of each path, with no count, so a client that is far behind
  gets the newest change of each path and no `RESYNC_REQUIRED`. The memory is
  one change for each path that the session folder held, also a deleted one,
  until the endpoint goes away: a client that is behind must still get a
  delete.
- The feed watches the session folder with the folder watcher that the host
  gives in `folderWatch` (FolderWatch). At each batch of the watch, the feed
  reads the tree again and records the difference as one change. The stream is "not proved"
  until a marker proves it: then the feed reads the tree one time, and that
  read finds each change that the stream lost before the proof. A batch of
  lost events also gives one full read. `cursor`, `changes` and the mutations
  do not wait for the proof, and the feed gives no error before it. The marker
  is a `chmod` of the session folder to the mode that it has: it makes no
  file, but it changes the status change time (`ctime`) of the folder. Only
  `WATCH_NOT_STARTED` ends a subscription, when the watch cannot start.
- The verbs read one table of names (`FileNames`). Each verb takes the
  parameter names with these aliases. A field of the endpoint takes the name
  of the parameter alone:

  | Parameter | Aliases |
  |---|---|
  | `path` | `file`, `filePath`, `filename`, `pathname`, `dir`, `directory`, `folder`, `dirpath`, `id`, `fileId`, `fileID` |
  | `content` | `text` |
  | `pattern` | `query`, `regex`, `regexp`, `search`, `expression` |
  | `find` | `oldText`, `oldString`, `old`, `search`, `from`, `before`, `original` |
  | `replace` | `newText`, `newString`, `new`, `to`, `after`, `replacement` |
  | `limit` | `first`, for a page of a list or a search (the standard name of the catalog) |

  `name` is not an alias of `path`. A call that gives two names of one
  parameter uses the first one in the order of this table, so in `tools.files`
  `{ file: "a.txt", id: "7" }` is the file `a.txt`, and `{ file, filePath }` uses
  `file`. The git verbs and the export of a session take the same names of a
  path, in the same order. In `edit`, `text` is the content only when the call
  gives no `find` by any of its names: `Find`, `oldText`, `oldString`, `search`
  and the others of this table.
- `Query.glob` and `Query.grep` obey the ignore rules of git and the
  `excludePatterns` of the host, as their verbs do.
- `tools.files.glob` and `Query.glob` give one page of the matching files,
  newest first. The verb takes `limit` and `cursor`, the names of a page of
  each tool verb (`ListPaging`); the field takes `first` and `after`, the
  names of the endpoint. The size of the page has a default of 10, and there
  is no maximum. Send the `nextCursor` of a page as `cursor` (`after` in the
  endpoint) to get the next page. `total` counts each match of the whole
  search. Each page walks and sorts the whole folder tree again. A bad size or
  cursor gives the shared page codes: the correction of the verb starts with
  `INVALID_PAGE_SIZE: ` or `INVALID_CURSOR: `, and the endpoint gives the code.
  `tools.files.glob` took `first` and `after` before, and keeps no alias of
  them: each name that a verb does not know has no effect, so a snippet that
  still gives `first` gets a page of the default size, and a snippet that
  still gives `after` gets the first page again.
- An error of the endpoint has one of these codes:

  | Code | The cause |
  |---|---|
  | `NOT_FOUND` | Nothing is at the path of a change or a remove. |
  | `FILE_EXISTS` | `addFile` has a path where there is a file or a folder. |
  | `FILE_READ_ONLY` | A mutation on a read-only session. |
  | `INVALID_FILE` | The verb refuses the call. The message has the correction of the verb. |
  | `FILE_EDIT_NEEDS_READ` | A rule denies the read of a file that the call edits by its content. The file can be written whole, with `content`. The verbs give the same code at the start of their `correction`. |
  | `PATH_REFUSED` | The path is outside the session, or the path guard refuses it. |
  | `PATH_DENIED` | The host denies the path to the session (`deniedPaths` of `withFiles`). No other spelling of the path, and no link to it, gets to it. |
  | `INVALID_PAGE_SIZE` | `first` of `Query.glob` is below 1. The same code as each page of the other nouns. |
  | `INVALID_CURSOR` | `after` of `Query.glob` is not a cursor of this search. The same code as each page of the other nouns. |
  | `FILE_UNREADABLE` | The file is there, but it cannot be read. |
  | `GIT_FAILED` | The git repository of the session folder cannot be read. |
  | `RESYNC_REQUIRED` | The `changes` subscription cannot continue after the cursor. Do the three steps of a client that follows the files again. |
  | `WATCH_NOT_STARTED` | The watch of the session folder cannot start, so no change of the disk comes, and each `changes` subscription ends with this code. Query the files to see the changes. |
- `addFile` makes a new file. A path that has a file or a folder gives
  `FILE_EXISTS`, and the call changes nothing, also when another program makes
  the file at the same moment. The `write` verb of the model still replaces a
  file that is there.
- `updateFile` and the `edit` verb of the model change a file that is there,
  with the same rules. With `content`, they replace the whole file. With `find`
  and `replace`, they edit the file. A call with the two, or with none of them,
  and a path that has no file change nothing. The endpoint gives `INVALID_FILE`
  or `NOT_FOUND`, and the verb gives a `correction`.
- A `find` applies when it is an `N:HH` or `N:HH|text` anchor, or when it is
  a text of the file. The text can have other line endings, other spaces at
  the start and end of its lines, or ASCII in place of typographic quotes,
  dashes and spaces. Each line of the `find` must be equal to its line of the
  file. A `find` that is only similar to a text of the file never applies,
  however similar it is, also when its first and last lines are equal to lines
  of the file. The edit changes nothing, and the status is `nearMiss`: the
  most similar lines come first, one page of them, and a note counts the
  rest. Send the exact text or an anchor.
- `patchFiles` gives one result for each file of the patch. `action` is `added`,
  `modified`, `deleted` or `moved`, `path` is the path of the file, and `movedTo`
  is the new path of a moved file. One patch is one change in the `changes`
  subscription.
- A patch that fails changes no file, in `patchFiles` and in the `patch` verb of
  the model, with the limits below. When a write fails after other writes of the
  patch, the patch undoes those writes. An add, or a move to a new path, does not
  replace a file that another program makes at the same moment: the patch fails.
  Three limits stay. A crash of the process during the writes can leave a part of
  the patch. The write that fails can leave a new file that it cannot remove, or
  an original file that it cannot put back: the correction gives the location of
  that file. If the undo also fails, the correction gives the cause, and the
  location of each original file that the patch did not put back.
- The message of an error gives each path in the session folder relative to that
  folder: the path of the file, the paths in the cause, and the location of a
  file that stays. The corrections of the verbs of the model give absolute paths.
- A patch that succeeds can leave a hidden copy of a file that it replaced or
  removed, when the system refuses the delete of that copy. The patch is still
  applied. The `note` of the `patch` verb, or `extensions.warnings` of the
  `patchFiles` response, gives the location of the copy, so that you can delete
  it.
- `removeFile` and `removeFolder` give the `id` and the `path` of the item that
  they removed. `removeFile` also gives `file`, the file that applies after the
  remove. It is always null, because a file has no layer. A path where there is
  nothing gives `NOT_FOUND`. A folder that is not empty needs `recursive: true`.
- The endpoint is also the group `files` of the one GraphQL namespace
  (`graphQLGroups`): a catalog keyed by a path. The `id` of a file is its path.
  `list` is `files`, `show` is `file`, `search` is `search`, `add` is
  `addFile`, `update` is `updateFile` and `trash` is `trashFile`. The group has
  no `restore` and no `emptyTrash`: `trashFile` moves a file to the macOS Trash,
  and Finder puts it back. The feed is `filesChanged`.
- `Query.file(id:)`, `addFile`, `updateFile` and `trashFile` take the `id` of
  the file: its path. They take no other name for it: `path` is not a name of
  that `id`.
- `Query.files(path:filter:first:after:)` gives a page of one level: the items
  in the folder `path`, or in the session folder with no `path`, in path order.
  The filter term `under:<folder>` gives each item at each level below that
  folder in place of one level, for example `files(filter: "under:.")` for the
  whole tree. Each other filter key is `name`, `path` or `kind` (`file`,
  `folder` or `package`). Each page has `total`, the count of the items of the
  whole list after the filter.
- `File.text(start:end:)` gives the whole text of a file that is UTF-8 text.
  With `start`, `end` or the two, it gives the lines from the 1-based line
  `start` to the 1-based line `end`, each with its line end, as `read shell`
  takes a range. A range after the last line gives an empty text. A `start`
  below 1, or an `end` before `start`, gives `INVALID_FILE`. `text` is null for
  a folder, a package and a file that is not UTF-8 text.
- `Query.search(query:glob:path:filter:first:after:)` gives a page of the
  hits of `search files` of the `files` tool, with `query` as its pattern: each
  hit is a matched line, with the `path`, the `line`, the `text` and `isMatch`.
  The field gives no context line, the same as the default of `search files`
  and of grep, ripgrep and `git grep`. The filter `is:match` keeps the matched
  lines. The page
  also gives `total` and `rows`, the shared `SearchRow` of the unified search,
  one row for each hit.
- `trashFile(input: { id, recursive })` moves a file or a folder to the macOS
  Trash, with the checks of `trash file` of the `files` tool, and gives the item
  as it was before the move.
- The tree of `Query.files` has each file and each folder, whatever the folder
  holds. It does not give a hidden path, a symbolic link, a path that git ignores, or a
  path that an exclude pattern of the host names. A package, for example an
  `.rtfd` document, is one item, and the folders in it are part of it. The
  folder of another repository in the repository of the session is one item too.
- With `under:`, `Query.files(path:)` gives only the items below that folder,
  at each depth. The folder itself is not in the result. The path of an item in the session folder stays relative to it, and the
  path of the session folder is `.`. The path of an item that is only in another
  root of the session is absolute. Thus a file has the same `id` in `Query.files`
  and in `Query.file`, also when the other root holds the session folder. The
  `excludePatterns` of the host are relative to the session folder for each
  `path`, and they exclude no item outside it. A
  folder that the whole tree does not show, for example a hidden folder or a
  package, gives no item. There is one exception: the nearest repository that
  contains the folder of the call gives the files and the ignore rules, the same
  as for `glob` and `grep`. Thus a call for the folder of another repository, or
  for a folder in it, gives the files of that repository, also when the
  repository of the session ignores it. The `changes` subscription tells only
  about the tree that `Query.files` with no `path` gives. Thus, when the session
  folder is in a repository, it does not tell about a file of an inner
  repository. The field refuses the same paths as the verb `list`: a
  path outside the session gives `PATH_REFUSED`, and a path with no folder, or with
  a file, gives `INVALID_FILE`. `Query.glob` gives the same codes.
- `size` is always the size of the whole file, also when `text` gives a range.
- When the git index and the disk give one folder two names that differ only in
  the letter case, the folder has the name from the list of the files while the
  list has a file in the folder, and else the name from the disk. Thus, when git
  has `docs/a.txt` and the disk has `Docs`, the remove of the last listed file
  in the folder changes the id of the folder from `docs` to `Docs`. Two
  different folders on a volume with case-sensitive names both stay. In the
  session folder, `glob` and `grep` give a listed file the same path as the
  tree, also when the `path` of the call is `Docs`: `docs/a.txt`. The host
  `excludePatterns` see that path. In another root, `glob`, `grep` and
  `Query.files` with a `path` give a file the same absolute path. The git index
  must name the session folder, and each folder that holds it, as the disk
  names it. When the index has another spelling there, `glob`, `grep`, the
  `changes` subscription and `Query.files` of the session folder show no file
  of that spelling, the same as before the other roots. `Query.files` of
  another root that holds the session folder joins a spelling that differs only
  in the letter case, as before. It shows no file of another spelling of the
  session folder.
- A folder goes out of `Query.files` only when it goes away or when a rule
  excludes it. A write of an ignored file into a folder changes no folder there.
- A write to a path that `Query.files` gives is one change in the `changes`
  subscription. The change is there when the response of the mutation comes. A
  write to a path that `Query.files` does not give is no change there. But when
  that write also makes a parent folder that `Query.files` gives, the new parent
  folder is one change.
- The model can call the verbs by the catalog names too, by the name of the
  field that does the same work and the names of its verb with the noun, and
  by the usual words for the work:

  | Verb | The other names |
  |---|---|
  | `read` | `show`, `get`, `getFile`, `showFile`, `readFile`, `readText`, `cat`, `view`, `open`, `catFile`, `viewFile`, `openFile`, `readTextFile` |
  | `write` | `add`, `create`, `new`, `addFile`, `createFile`, `newFile`, `writeFile`, `save`, `saveFile` |
  | `edit` | `update`, `change`, `updateFile`, `editFile`, `changeFile` |
  | `delete` | `remove`, `rm`, `del`, `removeFile`, `deleteFile`, `rmFile`, `delFile`, `unlink`, `unlinkFile`, `erase`, `eraseFile` |
  | `list` | `all`, `allFiles`, `ls`, `dir`, `listDir`, `listDirectory`, `readDir`, `lsDir`, `listFolder` |
  | `patch` | `patchFiles` |
  | `makeDirectory` | `addFolder`, `mkdir`, `makeDir`, `createDirectory`, `createDir`, `newDirectory` |
  | `removeDirectory` | `removeFolder`, `rmdir`, `removeDir`, `deleteDirectory`, `deleteDir` |
  | `glob` | `globFiles`, `matchFiles`, `find`, `findFiles`, `listFiles` |
  | `grep` | `grepFiles`, `searchFiles`, `search`, `rg`, `findText`, `searchText` |

  `add`, `create`, `new`, `update`, `change`, `all` and `allFiles` work only as
  `tools.files.<name>`.
- The table of the noun `file` has the names of the tags of the catalog
  contract: the verbs `tag` (alias `label`) and `untag` (alias `unlabel`), and
  the parameter `tags` (alias `tag`). A file has no tags yet, so no verb of
  `tools.files` takes them.
- In `tools.files`, `allFiles` is `list`, and `listFiles` and `findFiles` are
  `glob`. The endpoint takes none of them: its list is `Query.files`, and its
  search of the files is `Query.search`.

### Web

The web capability is off by default. Call
`withWeb(configuration:sessionConfiguration:)` on the builder to mount it. The
capability adds two verbs:

- `tools.web.search` searches the web. It gives ranked hits (title, URL,
  snippet). It never fetches a page.
- `tools.web.fetch` fetches one URL. It gives the page as markdown, text, or
  raw content. A snippet that omits `maxCharacters` gets the full page. A
  snippet that gives it (1 or more, with no maximum) gets one window, and
  `nextOffset` tells where the next window starts. Each fetch by URL downloads
  the page: there is no cache. The result names its page file in `page`. A
  fetch that gives `page` back with `nextOffset` reads the next window from
  that file, with no new download. A page that no fetch of the session gave is
  a correction. The download has no size limit: the body goes to a file, and a
  stop of the run ends the download. A host that wants a limit sets
  `WebFetchPolicy.maxBytes`, and `notes` tells when the download stopped
  there.

The page files stay, as the output of the shell does. No code removes them:
not at the end of a session, and not after a crash. The user removes them by
hand. Each response body and each converted page is one file in
`<pages>/<fetcher>/`. `<pages>` is `WebFetchPolicy.pageDirectory`. Its
default is `.web` in the temporary folder of the user. `<fetcher>` is a new
UUID for the fetcher of each session. A host can show their size from that
folder. The `page` handle of a result is valid only in its session, while
that session lives. A handle of another session, or of a session that ended,
gives a correction.

A snippet searches, and then fetches the pages that it selects, in parallel:

```js
const hits = await tools.web.search({ query: "swift structured concurrency" });
const pages = await Promise.all(
  hits.results.slice(0, 3).map(r => tools.web.fetch({ url: r.url, maxCharacters: 4000 })));
return pages.map(p => ({ url: p.url, title: p.title, head: p.content.slice(0, 400) }));
```

`withWeb()` with no arguments uses `WebConfiguration.fromEnvironment()`. That
configuration puts each keyed provider whose environment variable is set first,
in this order. The two keyless providers, `duckDuckGoHTML` and then
`braveHTML`, come last. When no variable is set, the search is keyless.

| Provider | Environment variable |
|---|---|
| `braveAPI` | `BRAVE_SEARCH_API_KEY` (or `BRAVE_API_KEY`) |
| `tavily` | `TAVILY_API_KEY` |
| `exa` | `EXA_API_KEY` |
| `serper` | `SERPER_API_KEY` |
| `kagi` | `KAGI_API_KEY` |
| `searxng` | `SEARXNG_URL` (the base URL of your instance, not a key) |

The capability tries the providers in list order. When a provider fails, the
capability tries the next provider and adds a line to `notes`. A provider that
sends HTTP 429 or 503 with a `Retry-After` time gets no request until its
cooldown ends. The cooldown is the time that the service gives, with no
maximum (RFC 9110, section 10.2.3): a number of seconds, or an HTTP date in
each of its three forms (RFC 9110, section 5.6.7). A response with no time
that the capability can read starts no cooldown. The provider is then skipped
only in that one search, also in its relaxed run. The next search asks it
again. Use
`withWeb(configuration: .keyless)` to read no environment, or give a
`WebConfiguration` with your own provider list. A second `withWeb` call
replaces the first: the last call wins. A key stays in Swift. The sandbox, the
rendered surface, and each result never show a key value.

### Git

The git capability is off by default. Call `withGit(root:deniedPaths:)` on the
builder to mount it. The capability adds eight verbs under `tools.git`:

| Verb | Arguments | Result |
|---|---|---|
| `tools.git.status` | none | `staged`, `unstaged`, `untracked`, and `renamed` paths, `isClean`, and the current `branch` (null for a detached HEAD, for a repository with no commit, and for a HEAD that could not be read) |
| `tools.git.branches` | none | the local `branches`, the `current` branch, and the `main` branch |
| `tools.git.changes` | `branch?`, `range?` | `branch` (`HEAD` for a detached HEAD), `parentBranch`, `range`, and the changed `files` |
| `tools.git.show` | `path?`, `ref?`, `offset?`, `limit?` | the `content` of the file at the ref (HEAD when you omit it), or of the whole commit when you omit `path`; `isCapped` and `nextOffset` when a `limit` stops before the last line |
| `tools.git.log` | `ref?`, `path?`, `skip?`, `limit?`, `cursor?` | one page of `commits`, newest first: `sha`, `shortSha`, `author`, `date`, and `subject`; `total` (null with a `path`); `isCapped` and `nextCursor` when more commits follow |
| `tools.git.commit` | `ref?`, `limit?`, `cursor?` | one commit (HEAD when you omit `ref`): `sha`, `shortSha`, `author`, `date`, the full `message`, the `parents`, one page of the changed `files`, each with `status`, `additions`, and `deletions`, and the `total` of the files; `isCapped` and `nextCursor` when more files follow |
| `tools.git.blame` | `path`, `startLine?`, `endLine?`, `limit?`, `rev?` | one row for each line: `line`, `text`, `state`, and the `sha`, `author`, and `date` of the commit (the work folder when you omit `rev`); `isCapped` and `nextStartLine` when a `limit` stops before the end of the range |
| `tools.git.diff` | `left?`, `right?`, `leftText?`, `rightText?`, `language?` | a semantic diff: a `summary` of the counts and the `changes`, one for each entity and one for each changed run of lines that no entity holds |

The verbs take other names of their arguments, from one table (`GitNames`):
`path` takes the names of a path of the files (`file`, `filePath`, `dir`, and
the others), `ref` takes `sha`, `commit`, `rev` and `revision`, and `rev` takes
`sha`, `commit`, `ref` and `revision`. Thus `tools.git.show({ sha })` is
`tools.git.show({ ref })`.

A snippet reads the changed files, and then diffs each file against HEAD, in
parallel:

```js
const changes = await tools.git.changes({});
const diffs = await Promise.all(
  changes.files.slice(0, 5).map(path => tools.git.diff({ left: `${path}@HEAD`, right: path })));
return { branch: changes.branch, parent: changes.parentBranch, diffs };
```

These are the rules of the capability:

- A list gives pages of `ListPaging.defaultSize` (10) items with a cursor: the
  commits of `log` and the files of `commit` (the decision of the user of
  2026-12-07). `limit` gives another count, with no maximum, and a value below
  1 is a correction. `total` is the number of items of the whole list: each
  file of the commit, and each commit of the log. A log with a `path` has a
  null `total`, because the count reads the diff of each commit of the
  history. To read the whole log in a snippet, give `limit: total`: one call
  is one walk of the history, and each page is a walk too. When
  more items follow, the result has `nextCursor`: give it as `cursor` to read
  the next page, with the same other arguments and with no `ref` and no
  `skip`. The cursor holds
  the commit that the ref named at the first call, thus a new commit between
  two calls does not move a page. `log` also takes `skip`: it leaves out that
  number of commits from the start of the log, in its order (each commit
  before its parents, then by time) and after its path filter (the first
  parent of a merge). That is not always `git log --skip`, which orders and
  simplifies a merge history in another way. A call that a host mounts directly has a text budget: a
  page that does not fit in it has the first items that fit, and `nextCursor`
  names the first item that was cut.
- `show` and `blame` give the lines of one text, not a list. Each gives the
  whole text when you give no range, the same as `tools.files.read`. `show`
  takes `offset` (the 1-based first line) and `limit` (the number of lines).
  `blame` takes `startLine`, `endLine`, and `limit`, and `offset` is a name of
  `startLine`. A given `limit` has no maximum. When a `limit` stops before the
  end, `nextOffset` and `nextStartLine` name the rest.
- A call of `runCode` that ends cancels each inner call, and each loop of the
  capability over commits, files, lines, or diffs stops at that cancel.
- The capability is read-only. No verb changes the repository. To change a
  file, use `tools.files.*`. To run a different git command, use
  `tools.shell.*`, when the host mounts those capabilities.
- The repository is the one that contains the root, and the root can be a
  folder below the top of the repository. Each path argument goes through the
  same path guard as the files capability, thus a path cannot go out of the
  root. Each path in a result is relative to the root, and a file outside the
  root is in no result. One exception: a path that reads history (`show`,
  `log`, `blame` with `rev`, and `diff` with `path@ref`) goes through the
  guard with `absentFolders: .accepted`. Thus the guard does not refuse a
  folder that a later commit removed. All the other checks of the guard stay
  the same.
- A mistake that the model can correct (an unknown ref, an unknown path, a
  bad range, or a root in no repository) does not throw. It comes back in the
  result as a `correction` field.
- The capability links libgit2. It does not need the `git` command on the
  machine.

The `deniedPaths` argument is necessary, and it has no default. It is the same
`FilesDeniedPaths` value as the `deniedPaths` of `withFiles`, and the same
path guard resolves it. Give `.none` when the capability can read each path
of the root. For example, the ACP agent can run in a repository at its home
(a dotfiles repository) that holds `secrets/addresses.json`:

```swift
let deniedPaths = FilesDeniedPaths([agentHome.appendingPathComponent("secrets/addresses.json")])
let builder = MultiTool.Builder(mode: .open)
    .withFiles(root: workspaceURL, deniedPaths: deniedPaths, folderWatch: .watcher(folderWatcher))
    .withGit(root: workspaceURL, deniedPaths: deniedPaths)
```

These are the rules of denied paths in the git capability:

- No verb writes the work folder or the index, so no verb has a write to
  refuse. A denied file stays as it is on the disk and in the index.
- A path argument in a denied path gets the refusal of the guard as its
  `correction`, with no content: the `path` of `blame`, `show` and `log`, and
  each side of the file mode of `diff`, with a ref or without one. The
  correction starts with "The host denies this path to the session".
- A list leaves out each file in a denied path: the lists of `status`, the
  `files` of `commit` (and their `total`), the `files` of `changes`, and the
  files of the automatic mode of `diff`.
- `status` and the automatic mode of `diff` also leave out a staged rename
  from or to a denied path, and the `files` of `commit` leave out a committed
  one, the same as `Query.diffs` of the `files` endpoint: the file at the new
  path holds the content of the old path. This holds when the denied path is
  outside the root too (a repository at the home, with the root in a
  subfolder of it). git finds no rename in a move that is not staged: such a
  move is a removal of the denied path, which no list names, and a new file
  at the open path, which the lists name with its content, the same as the
  `files` endpoint does. `changes`
  gives only the new path of each changed file, with no rename and no
  content.
- `show` of a whole commit gives no section of a denied file in its patch,
  also for a rename from or to a denied path, and also when the old path is
  outside the root.
- The guard resolves symbolic links, `.` and `..` parts and the letter case,
  the same as for the files capability. A path next to a denied path, and the
  folder that holds a denied file, stay open: `log` of that folder gives its
  commits.

`tools.git.diff` compares entities (functions, classes, keys, and other
entities), not lines. It has three modes: two inline texts with a `language`,
two files (`left` and `right`, each a path or `path@ref`), or no argument,
which diffs each changed file of the work folder against HEAD. It gets the
entities of a source file from FoundationModelsCodeContext for these
languages: Rust, TypeScript, TSX, JavaScript, JSX, Python, Go, Java, C, C++,
C#, Ruby, PHP, Swift, Elixir, and Bash. It reads these data formats: JSON,
YAML, TOML, CSV, and Markdown. A Vue file gives its `<script>` block to the
TypeScript or JavaScript parser. A file of each other type goes to the
fallback plugin, which compares chunks of lines: each paragraph (a run of
non-blank lines) is one chunk, and the blank lines are in no chunk. The
name of a chunk is the first line of its paragraph, thus a new paragraph is
one `added` change. An edit in the first line is a `renamed` change when
the matcher finds the two paragraphs similar enough, else a `deleted` and
an `added` change. A repeated first line gets ` (2)`, ` (3)`, and so on,
in the order of the file. Thus a new paragraph whose first line is the
first line of a later paragraph also changes the name of that paragraph. A
file with no blank line is one chunk. A changed line that no entity holds
(a comment, an import, or other text at the top level) is a change too,
with the `entityType` `lines` and a name such as `lines 12-14`.

On a detached HEAD (a checkout of one commit), `tools.git.changes` reads
HEAD itself, with no parent branch, and needs no `branch` argument.

`GitGraph(root:deniedPaths:)` is the `git` GraphQL endpoint: the same repository as a
graph, with the session-folder scope. The git capability does not give it in
`graphQLEndpoints`. It gives it only as the group `git` of the one GraphQL
namespace (`graphQLGroups`): a group of the form `graph`, with no changes,
and a field for each root query field. The schema is in
`Tests/FoundationModelsMultitoolTests/Goldens/git.graphql`.

- `Query.commit(ref:)` gives one `GitCommit`, or null for a ref that names no
  commit. A commit is a node: its `parents`, its changed `files`, its `diff`
  and the `blame` of a file at the commit are fields of it.
- `Query.commits` gives the pages of `tools.git.log`, `Query.branches` and
  `Query.branch(name:)` give the local branches, and `Query.changes`,
  `Query.blame` and `Query.diff` do the work of the verbs of the same names.
  A branch points to its `commit` and its `parent` branch. Each blame line
  points to its `commit`.
- `Query.status` is the working tree: its `branch`, its `head` commit, and
  its changed `files`, each with the diff that the `files` endpoint gives.
- Each list gives pages with `first` and `after`. The endpoint only reads: it
  has no mutation. It has no `changes` subscription, because the git
  capability has no watch source of the repository.
- A path outside the session folder gives `PATH_REFUSED`, a denied path gives
  `PATH_DENIED` (the code of the `files` endpoint), a folder in no repository
  gives `GIT_FAILED`, and a correction of a verb gives `INVALID_GIT_REQUEST`.
- The lists and the diffs of the endpoint follow the rules of denied paths of
  the verbs: no denied file in `status`, in the `files` of a commit or in
  `changes`, and no section of a denied file in the `diff` of a commit, also
  when its `path` is a folder that holds a denied file.

### Environment

The environment capability is off by default. Call `withEnvironment()` on the
builder to mount it. The capability adds three verbs under
`tools.environment`:

| Verb | Arguments | Result |
|---|---|---|
| `tools.environment.variables` | `name?` or `prefix?` | the environment `variables` of the process, each with `name` and `value`, in name order. With no argument, each variable. With `name`, only the variable with that exact name. With `prefix`, each variable whose name starts with that text. The match is sensitive to case |
| `tools.environment.os` | none | the platform `name`, the `version` (`major.minor.patch`), the `build` text, the processor `architecture`, the `hostName`, the `userName`, the `homeDirectory`, the `processorCount`, the `physicalMemoryBytes`, and the `locale` |
| `tools.environment.now` | `timeZone?` | the date and the time now: `iso8601` (the local time with its offset), `utc`, `date` (`yyyy-MM-dd`), `time` (`HH:mm:ss`), `weekday`, `timeZone`, `utcOffset`, and `epochSeconds`. With no argument, the time zone of the session. With `timeZone`, that IANA time zone (for example `Europe/Paris`) |

A snippet reads the date, the operating system, and the language variables:

```js
const { date, weekday, timeZone } = await tools.environment.now({});
const { name, version } = await tools.environment.os({});
const { variables } = await tools.environment.variables({ prefix: "LANG" });
return { date, weekday, timeZone, os: `${name} ${version}`, variables };
```

These are the rules of the capability:

- The capability is read-only. No verb changes the environment of the process.
- Each verb reads the live value at each call. Thus a value that changes
  between two calls shows in the second result.
- A mistake that the model can correct (a `name` that is not set, `name` and
  `prefix` together, or an unknown time zone) does not throw. It comes back
  in the result as a `correction` field.
- The text of `now` uses the Gregorian calendar and the `en_US_POSIX` locale.
  Thus the text does not change with the locale of the user.
- A second `withEnvironment()` call is a second claim on the noun
  `environment`, and `buildRegistry()` fails.

`EnvironmentCapability()` gives the same capability.

The capability also gives the `environment` GraphQL endpoint (`now`, `os` and
`variables`) as the group `environment` of the one GraphQL namespace
(`graphQLGroups`): a group of the form `graph`, with no changes. It gives no
endpoint in `graphQLEndpoints`, so a host serves no new endpoint.

### The MCP server registry

`MCPServersTool(registry:)` gives a model the `mcpServers` tool over the
`MCPServerRegistry` of the host. The tool also gives the `mcpServers` GraphQL
endpoint to the clients of the host. An MCP server is a noun of the catalog
contract. The tool reads one table of names (`MCPServerNames`), and the
endpoint takes the name of each field alone:

| Operation of the tool | Aliases of the verb | Field of the endpoint |
|---|---|---|
| `list mcp servers` | `all` | `Query.mcpServers` |
| `show mcp server` | `get` | `Query.mcpServer` |
| `search mcp servers` | `find` | `Query.searchMCPServers` |
| `add mcp server` | `create`, `new` | `Mutation.addMCPServer` |
| `edit mcp server` | `update`, `change` | `Mutation.updateMCPServer` |
| `trash mcp server` | `remove`, `delete`, `rm`, `del` | `Mutation.trashMCPServer` |
| `restore mcp server` | `untrash`, `putBack` | `Mutation.restoreMCPServer` |
| `empty trash` | none | `Mutation.emptyTrash` |
| `enable mcp server`, `disable mcp server` | none | `Mutation.updateMCPServer` with `enabled` |
| `tag mcp server`, `untag mcp server` | `label`, `unlabel` | none yet |
| `list diagnostics` | `all` | `Query.diagnostics` |
| none | none | `Query.cursor` |
| none | none | `Subscription.changes` |

- The key of a server is `id`. The tool also takes the aliases `name`,
  `mcpServerName`, `mcpServerId`, `mcpServerID` and `server`. The endpoint
  takes `id` only. Its value is the name of the server, and the item gives it
  also as `name`. `server` is another name of the noun:
  `add server` is `add mcp server`.
- A rename is `edit mcp server` or `updateMCPServer` with `newName`, which has the
  alias `newId` in the tool.
- The `command` of `add mcp server` and `edit mcp server` takes the names of a
  command of the shell, `cmd`, `script` and `commandline`, in the tool.
- A list and a search give pages of 10. The tool takes `limit` and `cursor`, and
  the endpoint takes `first` and `after`. `mcpServers` gives an `MCPServerPage`
  with `items` and `nextCursor`, and `searchMCPServers` gives an
  `MCPServerSearchPage` with `items`, `nextCursor` and `unknownKeys`. The search
  takes `query`. In the tool, `query` has the aliases `text` and `q`, and
  `limit` and `first`, and `cursor` and `after`, are aliases of each other.
- `list mcp servers` and `mcpServers` take `filter`: a query in the one query
  syntax of the registry. The list gives each live server that matches the
  filter, in the stored order, then each record of the Trash that matches it,
  the newest first; a record of the Trash matches only a filter that names
  `trashed`. The filter does not rank; only the search ranks. A filter
  that does not parse is `INVALID_QUERY`. The filter is a part of the identity of
  the list, so a cursor of one filter is `INVALID_CURSOR` in a list with another
  filter. `list mcp servers` with no server that matches says so, and its line
  for the next page names the filter with the cursor.
- With a port of live sessions, `enabled` true connects the server in the
  sessions that start after the change and again in each running session that
  had it, and `enabled` false disconnects the server now. `enable mcp server` and
  `disable mcp server` are this edit. A host gives the live connections through
  the `MCPServerConnections` port of the registry: `MCPSessionConnections` is
  the port of this package, to which the host attaches the connected servers of
  each session. Through the port, `enabled` true starts a new connect in each
  session where the server faulted or is disconnected, and `enabled` false
  disconnects the server in each session: the program of a stdio server ends,
  the connection of an http server closes, and the `SurfaceRefresher` of the
  session takes its verbs off the surface at the next submission boundary. A
  call of one of its tools before that boundary gets `MCP_SERVER_DISABLED`
  (`MCPServerDisabledRefusal`), and a call in flight at the disconnect ends as
  `MCPServerError.lost` with the reason of the disable. With no port, a server
  has no connection here, a running session keeps its connections, and the
  answer of a switch says that the change applies to the sessions that start
  after it.
- With a port of live sessions, an edit of the settings of a server (the url,
  the headers, the command, the args, the env, or a new value of a secret) gives
  the new settings to each running session that had the server
  (`MCPServerConnections.edit(_:to:)`). A server that is on makes a new connect
  with them at once, and the old connection closes. A server that is off keeps
  them, and an enable connects it with them, never with the old address, the old
  program or the old secret. No live object keeps the old settings. When a new
  value of a secret is stored and the change then fails (a save that fails, or a
  second secret that the user declines), each running session gets the settings
  of the stored server, with the new value. Each new value of a secret of a name
  (an add, an edit, a rename or a question to the user) also takes the old
  settings away from each server of the name that a trash took out of a session:
  a restore of its record does not connect it in that session, a call is refused
  with `MCP_SERVER_EDITED`, and a new session has the server. An edit that
  stores no secret leaves a trashed server as it is. The host gives
  `MCPSessionConnections(logger:transports:)` the maker of a transport factory
  from an entry, because the host resolves each `keychain:` reference. A port
  with no maker cannot connect with the new settings: an edit closes the
  connection of each session and forgets the old settings, a call of one of its
  tools is refused with `MCP_SERVER_EDITED`, an enable does not connect it in
  that session, and the server comes back in a new session. The answer of `edit
  mcp server` and of an enable says which of these applies.
- Each item has `connections`: one row for each live session that has the server,
  with `sessionId`, `state` (`CONNECTING`, `READY`, `DISCONNECTED` or `FAULTED`)
  and the `reason` of a fault.
- Each item has `tags`. `tag mcp server` adds tags, and `untag mcp server` removes
  only the tags that it names. `edit mcp server` and `updateMCPServer` take
  `addTags` and `removeTags`. Two tags are one tag when their `TagKey` of Extras
  is the same: the case and the separators do not count. A tag in the two lists,
  or an empty tag, is `INVALID_TAGS` (`TagEditError` of Extras). The endpoint
  takes the full list in the add.
- A server has a Trash, in the settings form of Extras (`TrashStorage`).
  `trash mcp server` and `trashMCPServer` move a server to the Trash and delete
  nothing; each trash makes a new record with its own `trashID`, at the time of
  the `now` clock of the registry. `restore mcp server` and `restoreMCPServer`
  put the newest record of a name back, or the record of `trashID`, at its old
  place. `empty trash`
  and `emptyTrash(input: EmptyTrashMcpServersInput!)` delete records for good
  and give `EmptyTrashPayload { count ids }`: a name selects each record of the
  server, a trash id one record, and no `ids` each record. The list with the
  filter `is:trashed` shows the Trash, the newest first; each item of the Trash
  has `trashID` and `trashedAt`. A storage that does not adopt `TrashStorage`
  has no Trash: a trash, a restore and an empty give `MCP_SERVERS_UNAVAILABLE`
  with the text "This host has no Trash.", and nothing changes. A restore checks
  the rules of the registry again, as an add does, and a live server with the
  name gives `MCP_SERVER_EXISTS`.
  Through the port of the live sessions, a trash disconnects the server in each
  running session, as a disable does: the program of a stdio server ends, the
  connection of an http server closes, and the verbs of the server go away at
  the next submission boundary. A call of one of its tools before that boundary
  gets `MCP_SERVER_TRASHED` (`MCPServerDisabledRefusal` with the cause
  `trashed`), and a call in flight ends as `MCPServerError.lost` with the
  reason "The MCP server “name” is in the Trash.". A restore connects the
  server again only when it is on; a server that is off stays disconnected,
  and a call of one of its tools gets `MCP_SERVER_DISABLED`. The port keeps
  the servers that each trash disconnected, by the `trashID` of its record,
  and no new connect connects them again: a new server with the name, its
  enable or its disable, and a restore of another record of the name change no
  server that the trash of a record disconnected, and that server keeps the
  refusal of its trash. Only a restore of the same record puts its servers
  back, and its answer says so.
  A detach of a session, or an attach that replaces its servers, drops the
  servers that leave it. An empty of the Trash changes no running session.
- The MCP servers of a host are one list that the user can write, so the tags
  and `enabled` of a server stay in its entry, and the storage has no
  `isReadOnly` and the registry no facts file (Extras `docs/SHARED-SURFACES.md`,
  "Tags", rules (s) to (s3)). No host has a read-only list of MCP servers.
- `diagnostics` gives each rule that a stored server breaks, because a person can
  edit the settings file: `INVALID_NAME`, `RESERVED_NAME`, `RELATIVE_COMMAND`,
  `INVALID_URL` (each `ERROR`) and `LITERAL_SECRET` (`WARNING`).
- A model never gives a secret value. The tool takes the NAMES of the secrets in
  `secretHeaderNames` and `secretEnvNames`, and the host asks the user for the
  values. The endpoint takes the VALUES from a person on a device of the user
  (a viewer with the trust `.userDevice`) in `headerSecrets` and `envSecrets`,
  and its `headers` hold only `keychain:` references. A call with no viewer (a
  model), or with a viewer with the trust `.external` (a client that is not a
  device of the user), that gives a value in `headerSecrets` or `envSecrets`
  gets `SECRET_VALUE_REFUSED` at each door (the endpoint, the composed endpoint,
  `graphql` and `tools.graphql`), before the gate, the checks of the host and
  the engine read the document, so the value goes to no Keychain item, no
  stored server, no notice and no error text (the user's D100 (d)). The
  resolvers of `addMCPServer` and `updateMCPServer` apply the same rule. The
  `mcpServers` tool has no input for a value, and it refuses `headerSecrets`
  and `envSecrets` with the same code, also in another spelling
  (`header_secrets`), in a wrapper object or in JSON text, before it asks the
  user anything. A variable with the name of such a field, and a value that
  `tools.graphql` or an `mcpServers` verb would drop, are refused too. A model
  can still give a `keychain:` reference in `headers` or
  `env`, or an empty or left-out secret input. The tool takes `env` as a list of
  `NAME=value` texts, because the operation macro takes no list of objects; the
  endpoint takes a list of `{name value}`.
- The check has a limit that we accept. It guards only `headerSecrets` and
  `envSecrets`. A token in a plain `env` value, in `url` or in `args` is not
  guarded, because no rule can tell a token from a plain value by how it looks.
  Such a value is then only a value that the model had already. The answers of
  the `mcpServers` tool name each env variable and each header, and do not show
  a value. A GraphQL read of `env` shows a plain value as it is; `headers` and
  each secret show only the `keychain:` reference.
- A host that records the arguments of a call, for example in a hook, a
  transcript or telemetry, reads the paths of a secret value from
  `SecretArgumentPaths.paths`, and removes their values with
  `SecretArgumentPaths.redact(_:)`. The list and the check have one source, so
  the host applies the rule of this package and keeps no copy of it. The paths
  name the mutations of the `mcpServers` endpoint; the fields `add` and
  `update` of the composed group `mcpServers` take the same input objects, and
  `redact` finds a field of a secret value by its name at any depth, so it
  covers both. The check of the host for each call inside a `runCode` snippet
  (`InnerCall.argumentsJSON`) gets the arguments with each secret value
  removed. `redact` cannot read a snippet that builds the name of a field of a
  secret value in its code (for example `"header" + "Secrets"`): a host reads
  the arguments of each call of the snippet from its inner call check, not
  from the code of the snippet.
- `redact` hides the place of each secret value. When it cannot find the place
  in a text that names a field of a secret value (a snippet, a document that
  does not parse), it replaces the whole text with the mark. A host whose rules
  read the arguments uses `SecretArgumentPaths.redaction(of:)`, which gives the
  redacted `value` and `hidesText`, so the host need not compare texts.
  `hidesText` is false only when each mark is at secret settings (`{name,
  value}` objects) under a key named exactly `headerSecrets` or `envSecrets`.
  When it is true and a rule needs the text, the host refuses the call with a
  code of its own (fail closed). The inner call check gets
  `InnerCall.hidesText`, which is true for each mark, because a call inside a
  snippet is a call of a model. No text of a built-in verb (a shell command, a
  file) changes: such a verb takes no secret value of this package, so a rule
  about `git push` sees `git push origin main # headerSecrets`.
- A client that follows the servers does three steps. First it queries `cursor`,
  then it queries the servers in a second request, then it subscribes to
  `changes(after:)` with that cursor. One request with both is not safe, because
  the fields of one query are resolved at the same time. A change means "read the
  server again": `added`, `changed` and `removed` hold ids. A rename gives the old
  id in `removed` and the new id in `changed`. A change of a connection gives the
  id in `changed`. A trash gives the id in `removed`, and a restore gives it in
  `added`; an empty of the Trash changes no live server, so it gives no change
  (Extras `docs/SHARED-SURFACES.md`, "The Trash", form 2).
- The change log is `KeyedChangeLog` of Extras, keyed by the name of a server.
  It keeps the newest change of each server, with no count, so a client that is
  far behind gets the newest change of each server and no `RESYNC_REQUIRED`.
  The memory is one change for each server name that the log saw, until the
  endpoint goes away.

There is one kind of connection: a client with a valid token has full access.
Each client reads and changes the servers. An error of the endpoint has one of
these codes:

| Code | The cause |
|---|---|
| `NOT_FOUND` | No server has the id, or no record of the Trash has the name or the `trashID`. |
| `MCP_SERVER_EXISTS` | A server has the id already, also for a restore of a record whose name a live server has. |
| `INVALID_MCP_SERVER` | The id is not valid or reserved, or a field of the input breaks a rule. |
| `INVALID_TAGS` | A tag is in `addTags` and in `removeTags`, or a tag of `tags`, `addTags` or `removeTags` is empty. |
| `MCP_SERVERS_UNAVAILABLE` | The storage of the host has no Trash, so a trash, a restore or an empty cannot run. |
| `INVALID_PAGE_SIZE` | A page has a limit below 1. |
| `INVALID_QUERY` | The query of a search or the filter of a list does not parse. |
| `INVALID_CURSOR` | The cursor names no server of the list, or it belongs to another query or another filter. |
| `SECRET_DECLINED` | The user gave no secret. |
| `NO_SECRET_STORE` | The host cannot store a secret. |
| `SECRET_VALUE_REFUSED` | A call with no viewer (a model), or with an `.external` viewer, gave a value in `headerSecrets` or `envSecrets`. Only a person on a device of the user gives a secret value. A token in a plain `env` value, `url` or `args` is not guarded (see the limit above). The same code also refuses such a call with no secret value when an argument has a text that the redaction hides, for example a text that names `envSecrets`, because no check can read what is hidden: at the composed endpoint (`graphql`, `tools.graphql`) when the host has a field check, and for a call in a snippet of a GraphQL tool of the host that can take a secret value. |
| `RESYNC_REQUIRED` | The `changes` subscription cannot continue after the cursor. Do the three steps of a client that follows the servers again. |

### Questions from an MCP server

An attached MCP server can ask the user a question with
`elicitation/create`. `MCPServer` gives it to the `ToolContext` of the call
that the question is for, and the question is an item of the Needs Input list
of that session. There is no other way to a person. Each `tools/call` sends its
request id as `_meta.progressToken`. When the server sends that token back in
the `_meta` of `elicitation/create`, the question goes to that call. When the
server sends no token, or a token that names no call in flight, the question
goes to the one run that holds each call in flight. Two inner calls of one
snippet are of one run. Calls in flight from two or more runs are not linked to
one of them. A question that no run can answer ends with `cancel`: for example
a call on a bare `LanguageModelSession`, which has no `ToolContext`.

A form question of a server is never sensitive: the MCP specification does not
let a server ask for a secret in form mode.

The question tells the host that the server asks: its `typedSource` is
`.mcpServer(<name of the server>)`, and its `source` text is that name.

`userPresence` is a required argument of `MCPServer`, with no default. Each
host must tell if a person can answer. With `.interactive`, the client
declares the elicitation capability with `form` and `url`, and a question goes
to a run as above. With `.headless`, the client does not declare the
elicitation capability, and each question ends at once with `cancel` and a
reason.

A decline or a cancel that has a reason sends it in `_meta.reason` of the
result. `MCPServer` also gives a reason for each decline and each cancel that
it makes itself: for example a headless session, a question with no answerer
or with no link to one call, a form schema outside the supported subset, or a
URL that is not valid. A URL flow that waits for its completion ends with
`cancel` and a reason when the connection disconnects or reconnects, because
its completion cannot come. A newer URL flow under the same elicitation id
ends the earlier flow the same way, with `cancel` and a reason, and never with
`accept`.

### Sessions

A session is a catalog noun, as a file and an MCP server are. Make the tool with
`SessionsTool.init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:)`
over the session directory of the host, and mount it with `withSessions(_:)`. The
`sessions` GraphQL endpoint gives the same work to the clients of the host. The
tool reads one set of name tables (`SessionNames`), and the endpoint takes the
name of each field, argument and input field alone.

These are the operations that a session has as each catalog noun has them:

| Operation of the tool | Aliases of the verb | Field of the endpoint |
|---|---|---|
| `list sessions` | `all` | `Query.sessions` |
| `show session` | `get`, `check` | `Query.session` |
| `add session` | `create`, `new`, `start` | `Mutation.addSession` |
| `edit session` | `update`, `change`, `rename` | `Mutation.updateSession` |
| `trash session` | `remove`, `delete`, `rm`, `del` | `Mutation.trashSession` |
| `restore session` | `untrash`, `putBack` | `Mutation.restoreSession` |
| `empty trash` | none | `Mutation.emptyTrash` |
| `search sessions` | `grep`, `find` | `Query.searchSessions` |
| none | none | `Query.cursor` |
| none | none | `Subscription.changes` |

- A client that follows the sessions does three steps. First it queries `cursor`,
  then it queries the sessions in a second request, then it subscribes to
  `changes(after:)` with that cursor. One request with both is not safe, because
  the fields of one query are resolved at the same time. A change can come that
  the state already has, thus the client reads the session of each change again.
- The change log is `KeyedChangeLog` of Extras, keyed by session. It keeps the
  newest change of each session, with no count, so a client that is far behind
  gets the newest change of each session and no `RESYNC_REQUIRED`. The memory
  is one change for each session that the log saw, until the endpoint goes
  away.
- A session has the Trash (Extras SHARED-SURFACES, Form 3). `trash session`
  moves the session to the Trash: it stops all its work, also its background
  runs, and hides it from the lists. It deletes nothing. `restore session` puts
  it back in the lists. `empty trash` is the one delete of a session: with
  `ids` it deletes those sessions in the Trash, and with no `ids` each session
  in the Trash, with their subagent sessions. An empty list of `ids` is
  `INVALID_SESSION`. `Mutation.emptyTrash` gives
  `EmptyTrashPayload { count, ids }`. The operation `empty trash` takes the
  alias `id` for `ids` in the tool. The input field `ids` takes no alias. The
  `id` of a restore and each id of an empty of the Trash look at the sessions
  in the Trash for a short id and a slug.
- The state of a session in the Trash is `trashed` in the tool and `TRASHED` in
  the endpoint, and `Session.trashedAt` gives the time of the trash. `list
  sessions` with the state `trashed` and `Query.sessions` with the filter
  `is:trashed` give the sessions in the Trash. The change feed gives a trash and a restore in
  `changed`, and each session that `emptyTrash` deleted in `removed`.
- The names of the Trash are those of the shared Trash table of Extras
  (`NounAliasTable.makeCatalog(..., trash: true, trashIdentity: .itemID)`).
  `archive session`, `unarchive session` and `archiveSession` get the answer
  of an unknown name.
- `edit session` has the work of the old operations `rename session`,
  `pin session` and `unpin session`. `rename` is an alias of `edit`. A call of
  `pin session` or `unpin session` gives a corrective that names
  `edit session` with `pinned`.
- `show session` with no `id` gives the list. `Query.session` needs the `id`.
- `edit session` changes each field that the call gives. `addTags` adds tags and
  `removeTags` removes tags; the other tags stay. A tag in the two lists is
  refused. So two callers
  do not lose a change.
- `find` is the universal alias of a search in the tool: `find sessions`
  searches the transcripts, as `search sessions` does. The endpoint takes
  `searchSessions` only.
- The page of `searchSessions` also gives `rows`, the shared `SearchRow` of
  the unified search, one row for each item: the session id, the noun
  `session`, the title (else the slug), the snippet of the best hit, and the
  sorted matched keys of the hits. The snippet runs `read session`. Thus
  `sessions` is a section of the root `search` of `sah`. It is a `server`
  group, so it gives its section also for a call with no session.
- `Mutation.startSession` is the old form of `addSession`. Its input has
  `agentId` and `cwd`.

The `path` of `export session` takes the names of a file of the files that it
has not already, in the tool: `filePath` and `pathname`, after `file` and
`fileName`. `Session.export` takes `path` only. A folder (`dir`, `directory`,
`folder`, `dirpath`) is not the file of an export. A call must name
`export session` in `op`: the tool does not infer a write from the keys of a
call.

These are the operations that only a session has:

| Operation of the tool | Aliases of the verb | Field of the endpoint |
|---|---|---|
| `read session` | none | `Session.messages` |
| `tag session` | `label` | `Mutation.tagSession` |
| `untag session` | `unlabel` | `Mutation.untagSession` |
| `fork session` | `branch` | `Mutation.forkSession` |
| `export session` | `save` | `Session.export` |
| `show share` | `get` | `Query.share` |
| `add share` | `create`, `new` | `Mutation.addShare` |
| `edit share` | `update`, `change`, `refresh` | `Mutation.updateShare` |
| `remove share` | `delete`, `rm`, `del` | `Mutation.removeShare` |
| `send message` | none | `Mutation.sendMessage` |
| `reply message` | none | `Mutation.replyMessage` |
| `read inbox` | none | `Mutation.updateMessage` |
| `read inbox`, as a read | none | `Query.inbox` |
| `read message` (GraphQL only) | none | `Message.text` |
| `read message` (GraphQL only) | none | `Query.message` |
| `read session`, and `read inbox` and `read message` as reads | none | `Query.messages` |
| none | none | `Query.pinnedSessions` |
| none | none | `Query.recentSessions` |
| none | none | `Query.unreadableFolders` |

- `tag` and `untag` each do a part of the work of `edit session`.
- The share is a noun whose key is the id of its session. `add share` of a
  session that has a share gives `SHARE_EXISTS` with its link. `edit share`
  changes the options that it gives and takes a new snapshot; with only the
  `id` it takes a new snapshot. `unshare session` is an alias of `remove share`.
  `share session`, `update share` and `stop sharing`, and the mutations
  `shareSession`, `updateSessionShare` and `stopSharingSession`, are gone.
- `read session` counts the messages of a transcript, as a read of a file counts
  the lines. `offset` is the number of the first message, and `entry` is the id of
  the entry of a search hit.
- `read inbox` reads the messages to the caller and marks them read. `Query.inbox`
  marks nothing. It runs `read inbox` as a read: the same name, so a rule on
  `read inbox` stops it, with the fact `read` only, so no rule reads the query
  as a change. `Query.messages` runs it too, with `read session` and `read message`.
- `updateMessage` with `read: true` marks one message to a session read, and with
  `upTo: true` also each unread message that came before it. A message that came
  after it stays unread. A marked message never starts a turn. `read: false` is
  refused, because a read message cannot become unread. A mark as read is only in
  the endpoint: the tool has no operation for it (the user, 2026-12-08). In a call
  of the agent, `sessionId` can name only the caller session. A client marks the
  messages of any session. `updateMessage` gives the messages that the call marked
  read; a message that was read already is not in the list.
- `read message` is an operation of GraphQL only, and only reads: a model does
  not see it in the tool. It is the identity of `Query.message` for the rules,
  and of `Message.text` with `read session`, because a read of the text of a
  message marks nothing read.
- `Query.message(id:sessionId:)` gives one message to a session, read or not
  read, and marks nothing. It is null when no message to that session has the id,
  or when you cannot see the session.
- `Query.messages(sessionId:filter:first:after:)` gives the read and unread
  messages to a session in pages, in the order of their delivery numbers, and
  marks none read. Each message has its `isRead`. The page is `MessagePage`, with
  `first` (the default is 10, with no maximum) and `after`. Its `total` is null,
  because the directory gives no count. The cursor holds the delivery number of
  the last message of the page, so a read mark or a new message between two pages
  does not break it: the next page starts after that number. Two messages of one
  millisecond keep the order of their delivery. The keys of `filter` are the names
  of the fields of `Message`, and `read`: `is:read` gives the read messages, and
  `not:read` the unread messages. `from` has the client of a user, or a sending
  session that you can see. A filter that matches few messages can read many
  messages of the directory for one page. The
  field runs `read session`, with its `sessionId` as the `id`, because it gives
  the text of the messages. A session that you cannot see gives an empty page.
- A read mark is one state for the account (the user, 2026-12-08). A message that
  one device or the session marked read is read on each device: `isRead` is true
  for each viewer, and `Query.inbox` of each device omits the message.

An external session is a session of another agent, for example of Codex. The host
reads them from its index:

| Operation of the tool | Field of the endpoint |
|---|---|
| `list external sessions` | `Query.externalSessions` |
| `count external sessions` | `Query.externalSessionCounts` |
| `read external session` | `Subscription.externalSessionUpdates` |
| `continue external session` | `Mutation.continueExternalSession` |
| `rebuild external session index` | `Mutation.rebuildExternalSessionIndex` |
| none | `Subscription.externalSessionChanges` |

The nouns of the tables are `session` (`sessions`), `trash` (`trash`),
`message` (`messages`), `inbox` (`inboxes`), `share` (`shares`),
`externalSession` (`externalSessions`) and `externalSessionIndex`
(`externalSessionIndexes`).

The parameters have these aliases in the tool. The endpoint takes the name of
each argument and input field alone:

| Noun | Parameter | Aliases |
|---|---|---|
| a session and its share | `id` | `sessionId`, `sessionID`, `session` |
| a session | `title` | `name` |
| a session | `folder` | `cwd` |
| a session | `agent` | `agentId` |
| a session | `thoughts`, `toolOutput` | `includeThoughts`, `includeToolOutput` |
| a session | `query` | `text`, `q` |
| a session | `entry` | `entryId`, `entryID` |
| a session | `anyoneWithLink` | `anyone`, `public` |
| a session | `path` | `file`, `fileName` |
| a session | `replace` | `overwrite` |
| `add session` | `message` | `firstMessage`, `prompt`, `text` |
| `fork session` | `message` | `firstPrompt`, `prompt`, `text` |
| `search sessions` | `trashed` | `includeTrashed` |
| `empty trash` | `ids` | `id` |
| a message | `to` | `address`, `target`, `recipient` |
| a message | `message` | `text`, `content`, `body` |
| a message | `inReplyTo` | `messageId`, `replyTo` |
| an external session | `source` | `agent`, `from` |
| an external session | `id` | `sourceId`, `sourceID` |
| an external session | `folder` | `cwd` |
| an external session | `automated` | `includeAutomated` |
| an external session | `name` | `title` |
| an external session | `fromTurn` | `from_turn`, `start` |
| an external session | `turns` | `count` |
| an external session | `entry` | `entryId`, `entryID` |
| a page of a list or a read of sessions in the tool | `cursor` | `after` |

- The `id` of a session accepts the id, the short id, or `@` and the slug.
- `list sessions` and `Query.sessions` have one `filter`: the query text of the
  metadata registry, with the keys of `SearchableSession` of the registry, for
  example `agent:<id>`, `workingDirectory:<path>`, `kind:subagent`,
  `state:working`, `parentID:<id>`, `startedBy:<id>`, `#<tag>` and
  `is:trashed`. The tool has no other filter. A call with a field that it had
  (`cwd`, `agent`, `tag`, `kind`, `state`, `parent`, `startedBy` or
  `includeRecorded`) lists nothing, and its corrective names the term. Both give
  the same sessions in the same order, with the same cursors.
- `Query.sessions(first:after:filter:)` gives one `SessionPage` (`items`,
  `nextCursor`, `unknownKeys`, `total`): the sessions, live and recorded, the
  newest first. With no `first`, a page has 10 sessions. A `first` below 1 gives
  `INVALID_PAGE_SIZE`. A filter that does not parse gives `INVALID_QUERY`, and a
  cursor of another filter gives `INVALID_CURSOR`. A page has no session in the
  Trash unless the filter names `trashed` (`is:trashed`). The cursor holds the id
  of the last session of the page, so a session that starts during a read comes
  before it and does not move the next pages.
- `list sessions`, `list external sessions`, `search sessions`, `read session` and
  `read external session` of the tool give pages of 10 when the call gives no
  `limit`. When more items follow, the answer gives the next call with its
  `cursor`. A page that does not fit in the context of the
  model gives its first items that fit, and the next call starts at the first item
  that it does not give.
- There is one kind of connection: a client with a valid token has full access.
  Each client sees each session, and does each operation of the endpoint, as the
  agent does.

An error of the endpoint has one of these codes, or a code of the GraphQL toolkit,
for example `INTERNAL` for an error of the host that has no code. After `INTERNAL`
from a mutation, a part of the work can be done: read the state before a new try. The
message of the error tells the cause. A read of a session that does not exist can also
give null or an empty list, with no error. The text of the tool starts with the code
for `NOT_FOUND`, `INVALID_SESSION`, `INVALID_QUERY` and `INVALID_CURSOR`.

| Code | What it means | What a client does |
|---|---|---|
| `NOT_FOUND` | The reference names nothing that the caller can use. | The request is wrong: do what the message tells, and read the state again before a new reference. |
| `AMBIGUOUS_REFERENCE` | The reference names more than one session. | The request is wrong: give the id of one session of the message. |
| `INVALID_SESSION` | An argument or a set of arguments is not valid. | The request is wrong: correct the argument that the message names. |
| `INVALID_QUERY` | The text of the search query is not valid. | The request is wrong: correct the part that the message names. |
| `INVALID_CURSOR` | The server cannot continue a list or a search from the cursor. | The request is wrong: start again with no cursor. |
| `INVALID_ADDRESS` | The address of a message names no target that the caller can use. | The request is wrong: give an address in a form of the message. |
| `INVALID_MESSAGE_ID` | The text is not the id of a message. | The request is wrong: give an id from the inbox. |
| `TRASHED_SESSION` | The call cannot use the session, because it is in the Trash. | The request is wrong: restore the session first, if it must not stay in the Trash. |
| `NOT_IN_TRASH` | The call cannot restore or delete the session, because it is not in the Trash. | The request is wrong: the session has the necessary state already, or move it to the Trash first. |
| `MISSING_CALLER` | The call acts for its own session, and it runs in no session. | The request is wrong: call it from a session. |
| `SOURCE_NOT_CALLER` | An agent sends only from its own session. | The request is wrong: remove `fromSession`. |
| `UNKNOWN_AGENT` | The server has no agent with the name. | The request is wrong: give the address of a session or the id of an agent that exists. |
| `MISSING_LAUNCHER` | The host cannot start a session. | A retry does not help: use a session that exists. |
| `LONG_MESSAGE` | The message is longer than the limit. | The request is wrong: send a shorter message. |
| `DEEP_CHAIN` | The message is too deep in a chain of messages. | A retry does not help: answer in the turn, and send no message. |
| `USER_MESSAGE` | A reply cannot answer a message of the user. | The request is wrong: answer in the turn, or send a message to a session. |
| `MISSING_MESSAGE_SOURCE` | The host cannot give the transcript as messages. | A retry does not help: use the other read that the message names. |
| `READ_FAILED` | The host failed to read the transcript. | A retry can help. |
| `MISSING_EXPORTER` | The host cannot export a session. | A retry does not help: the user can export it in the app. |
| `EXPORT_FAILED` | The host failed to make the text of the export. | A retry can help, or the user can export it in the app. |
| `FORK_CUT_OUT_OF_RANGE` | The cut of the fork is not in the history of the session. | The request is wrong: fork at the last completed turn. |
| `FORK_UNSUPPORTED` | The host cannot fork a session. | A retry does not help: start a new session. |
| `IMPORT_UNSUPPORTED` | The host cannot import a session. | A retry does not help: start a new session. |
| `MISSING_SEARCHER` | The host cannot search the transcripts. | A retry does not help: the user can search in the app. |
| `SEARCH_FAILED` | The host failed to search the transcripts. | A retry can help, or the user can search in the app. |
| `SHARING_UNAVAILABLE` | The host cannot share a session. | A retry does not help: the user can share it in the app. |
| `NOT_SHARED` | The session has no share. | The request is wrong: share the session first, if it must have a share. |
| `SHARE_EXISTS` | The session has a share already. | The request is wrong: use `edit share` to change the share. |
| `SHARE_FAILED` | The host failed to do the work on the share. | After a failed new share, the user must act: look at the shares in the app before a new try, because a retry can make a second link. After a failed read, update or stop, a retry can help. |
| `EXTERNAL_SESSIONS_UNAVAILABLE` | The host cannot read the sessions of other agents. | A retry does not help: the user can see them in the app. |
| `UNKNOWN_EXTERNAL_SESSION` | The index has no session with the source and the id. | The request is wrong: list the external sessions again, and give a source and an id from the list. |
| `NO_SOURCE_ACCESS` | The host cannot read the sessions of the source. | Check the source first. If it is correct, the user must give access in the app. Then a retry can help. |
| `FOLDER_UNAVAILABLE` | The host cannot use the folder for the new session. | Give a different folder, or the user must open the folder in the app. Then a retry can help. |
| `EXTERNAL_SESSION_FAILED` | The host failed to do the work on the external sessions. | Correct the argument that the message names. If it names none, a retry can help. Before a new continue, look if the new session exists. |
| `RESYNC_REQUIRED` | The subscription cannot continue after the cursor. | Do the three steps of a client that follows the sessions again. A retry with the old cursor does not help. |

Only `export session` of the tool writes a file. Thus the endpoint never gives these
codes, and the text of the tool gives only the message.

| Code | What it means | What a client does |
|---|---|---|
| `INVALID_PATH` | The path names no file in the session folder. | The request is wrong: give a file name or a relative path in the folder. |
| `FILE_EXISTS` | The file exists, and the call does not replace it. | The request is wrong: give a different path, or `replace` with true if the old file can go away. |
| `WRITE_FAILED` | The server failed to write the file. | Give a different path. A retry with the same path can help when the disk had the fault. |

### The check of each call in a snippet

A host gives a check that runs before each call inside a `runCode` snippet,
with `MultiTool.Builder.withInnerCallCheck(_:)`. The host checks the whole
snippet first, and then each call with this check, for example with
`RuleGate.check(_:inside:)` of FoundationModelsRules and the verdict of the
whole snippet. With no check, each call runs as before.

- Each path that a snippet can reach passes the check: each verb of a
  capability, each verb of an operation tool, each tool of an MCP server,
  and `searchTools`. A test calls each path of the registry, so a new
  capability cannot go round it. A snippet cannot call `tools.runCode`: that
  call gives a corrective, runs nothing, and no check sees it.
- The sandbox globals that read or change something pass the check too, with
  the name of the global as the `path` and the `op`: `status` has `read`;
  `cancel` has `read`, `change`, `network` and `delegate`, because the run
  that it stops can be a program, a call of an MCP server or another agent;
  `notify` and `progress` have `send`; `fullText` has `read`. The arguments
  are `completionToken`, `detail` or `id`. `help()`, `docs()` and `console`
  do not pass the check.
- A denied `status` or `cancel` rejects its promise. A denied notice does not
  reach the person, and the result of the run says so, because `notify()` and
  `progress()` do not wait. `fullText(id)` gives its text at once, so the check
  runs before the snippet, for each id that the code states. With a check,
  `fullText` of an id that the code does not state as one string gives no text.
- A snippet that only stands by gets the list of the open runs only when the
  check allows `status`.
- The check gets an `InnerCall`: the `path` (for example `shell.execute`), the
  `op`, the arguments as JSON (`argumentsJSON`), `facts` (`OperationFact` of
  Extras), `isReadOnly`, `isUnresolved`, `hidesText`, and `operation`
  (`OperationDescriptor` of Extras). With `hidesText`, the arguments have a
  mark that can hide a text that runs, and a rule that needs the text must deny
  the call.
  `operation` is the operation that the call runs: `edit file` for
  `tools.files.edit`. A check that classifies a call compares
  `operation.opString`, not `op`: `op` is the op of the binding,
  `"<verb> <noun>"` (`edit files`). `operation` is `nil` for a tool that
  tells no operation, for example a built-in verb. The arguments are the
  object that the tool runs with: after the merge of positional values, the
  renames (`cmd` is `command`) and the joins, and after the validation. A call
  with arguments that are not valid stops before the check and does not run.
- The facts: a built-in verb has its own (`files.delete` has `delete`, and
  `shell.execute` has each fact); an operation verb has the facts of its
  `@Operation` (`send message` has `change`, `send` and `delegate`,
  `add session` and `fork session` have `delegate`, `remove share` has
  `delete`, `add share` has `send`, `empty trash` has `change` and `delete`,
  each question of `ask` has `read` and `send`); an operation that changes
  something and declares no facts has each fact; a GraphQL document with only
  queries has the facts of its fields; each other call has each fact.
  `isReadOnly` is true only for facts that are `read` or `network`; a host that
  must stop each network call reads `facts`.
- `add`, `edit`, `enable` and `restore mcp server` have each fact, at the tool
  and at the GraphQL field, because each one can start a program that the model
  names.
- A GraphQL query has `read` and each fact of the operations of the marks of
  the fields that it selects, for example `network` for the share of a session.
  A root field of an endpoint of a host that no mark gives an operation adds
  `network`, and an operation of a host that changes something and has `change`
  alone gives the query each fact. A host gives each query field the mark of its
  read operation, so that a local query has no `network`, and marks each nested
  field that does work of its own.
- A call that changes something and shows data in its answer has `read` too:
  `write`, `edit`, `patch` and `removeDirectory` of `files`, `take` and
  `rollback` of `snapshots`, the file operations, the snapshot operations, and
  each change operation of `sessions` and `mcpServers` but
  `rebuild external session index`.
- `edit file` has `delete`, because a patch can delete a file. The four share
  operations of `sessions` have `network`, because the share is in iCloud.
- A web call (`web.search`, `web.fetch`, and `search web` and `read web` of
  `WebTool`) has `read`, `network` and `send`: the text of the model goes out
  with it, as the query of a search and as the url of a read.
- Each tool of an MCP server has each fact, with or without hints. A hint is
  the claim of the server that the rules check, so it removes no fact. Thus a
  host that asks a judge asks it for each MCP call that a rule can select.
- `isUnresolved` is true for a call that has each fact of `OperationFact`: a
  tool of an MCP server, a tool of no known kind (also a tool inside a
  wrapper), an operation that changes something and declares no facts, a
  GraphQL document that is not only queries, and a shell command.
  A host with more facts than `OperationFact` gives them to such a call too:
  with FoundationModelsRules, it gives `RuleWork.unknownFacts`, which has
  `first-read`.
- A call of `sessions` that gives the text of a message comes to the check one
  more time for each read of that content, as the same content does through
  `graphql` (the content decides, not the door). The `operation` and the `op` of
  such a call are those of the read, and its `path` is the path of the call.
  `read message` gets the session of the call as `sessionId`. The call runs only
  when the check allows each one.

  | Call | Also checked as |
  |---|---|
  | `read session` | `read message` |
  | `export session` | `read session`, `read message` |
  | `search sessions` | `read session`, `read message` |
  | `read inbox` | `read message`, `read session` |

- A direct call of the `sessions` tool does not go through the registry: the
  host checks the call itself, and gives the tool the same check with
  `SessionsTool.checkingContentReads(with:)`. The tool then asks it about each
  read of the table. A denial is the answer of the call, and the call does not
  run.
- Give the check before you read `registrySource`: a copy that you read before
  it, for example for a refresher of the MCP servers, has no check.
- A denied call does not run. Its promise rejects with `InnerCallDenied`, whose
  text is the code, the message, and the sentence that a retry of the same call
  gives the same result. The log has one `tools invocation denied` record with
  the tool name and the code, and no argument.

### The rules on a read through `graphql`

The gate of `graphql` gives a field to the checks of the host only when the
field names an operation. Thus each field of the groups of this package that
gives data names one, also in a document that only reads and when it selects no
content. A root mutation field names the operation that does its work, and a
field that gives the content of a file or of a transcript names its read
(`read file`, `read session`, `read message`, `read external session`). The
content decides, not the field: a transcript holds the messages to and from a
session, so `Session.messages`, `Session.export` and the text of a search hit
run `read session` and `read message`. These reads name an operation of a tool,
or a verb of a snippet when no tool has the operation:

| Group | Fields | Operation |
|---|---|---|
| `sessions` | `inbox` | `read inbox`, as a read |
| `sessions` | `messages` | `read session`, and `read inbox` and `read message` as reads: its filter reads the text |
| `sessions` | `message` | `read message` |
| `sessions` | `addShare`, `updateShare` | their change, and `show share`: they give the link |
| `sessions` | `importedFrom { sourceTitle }`, the external matches of a search | `read external session` |
| `sessions` | `Session.share` | `show share` |
| `sessions` | the feed of `changes` | `list sessions` |
| `sessions` | the feed of `externalSessionChanges` | `list external sessions` |
| `files` | `file`, `diffs`, `diff`, the feed of `changes` | `list files` |
| `mcpServers` | `MCPServer.diagnostics` | `list diagnostics` |
| `mcpServers` | the feed of `changes` | `list mcp servers` |
| `snapshots` | `snapshots`, `snapshot`, `checkpoints`, `checkpoint`, the feed of `changes` | `list snapshots` |
| `git` | `status`, `branches`, `branch`, `changes`, `blame`, `diff` | `status git`, `branches git`, `branches git`, `changes git`, `blame git`, `diff git` |
| `git` | `commit`, `commits` | `commit git`, `log git` |
| `git` | `GitCommit.blame`, `GitBranch.changes` | `blame git`, `changes git` |
| `environment` | `now`, `os`, `variables` | `now environment`, `os environment`, `variables environment` |

Thus one rule stops a verb in a snippet and the field of `graphql` that does the
same work. Only `cursor` names no operation: it gives a position in a feed of
changes. A test walks each schema and fails for a new field that names no
operation and is not on its list of reasons (`GraphQLReadCoverageTests`).

A check of a nested field gets the arguments of its root field, but an argument
that names an item (`id`, `sessionId`, `session`) only when the document shows
that the nested field is on that item, for example
`session(id:) { messages }`. Below `parent`, `children`, `startedBy`, the
sender of a message, or the result of `forkSession`, the check gets no id, so a
rule that is scoped to one item selects the call (`NestedFieldProof`). The
composed endpoint does this: a host that runs `GraphQLGate` on a package
endpoint itself gets the arguments as the gate gives them.

### Injected globals

The only globals beyond JavaScriptCore's standard ECMAScript environment that
a fresh `runCode` sandbox can reach:

- `console`
- `tools`
- `help`
- `docs`
- `status`
- `wait`
- `cancel`
- `notify`
- `progress`
- `fullText`

`fullText(id)` gives the full text of a `runCode` result that did not fit in the
context of the model. The host gives the limit (`ToolContext.modelTextBudget`),
and with no limit there is no cut. The mark at the end of a cut result gives the
call that reads the rest, for example `return fullText("01K…").slice(5120);`. The
offset counts UTF-16 units, the same as a JavaScript string.

When the JSON text of a returned string does not fit, the model gets the string with
no quotes, after a line that says that it is a string. The limit counts this line and
the mark too. When the string form does not fit and the JSON form fits, the model gets
the cut JSON text. `fullText(id)` gives the text in the form that the model got: the
string, or the JSON text. Each other value is always kept as its JSON text. When no
form of the result fits, the model gets the smallest one, thus a text that is smaller
than its cut form is never cut.

The texts are in the memory of the `runCode` tool of the session. A new `runCode` tool
has none of them: the host makes one after a restart of the process, and when it closes
a session and opens it again. A fork starts with a copy of the texts of that moment, and
then has its own texts. When the host gives new tools to the fork, the fork has none of
the old texts. `fullText(id)` throws an error for a text that the session does not have
now. The model then runs the snippet again.

A tool cuts a text only when it knows the free tokens of the context. When
`ToolContext.modelTextBudget` is `nil`, or when its `tokensLeft()` gives `nil`,
the model gets the full text, with no cut and no mark. No number of this package
replaces a value that is not known. This is true for `runCode`, and for each
other tool with this limit that a host mounts directly (`docs/SECURITY.md` has
the list).

- `modelTextBudget` is `nil` when the host gives no budget, and for each
  `tools.*` call in a snippet. The value of such a call goes to the snippet, not
  to the model.
- `tokensLeft()` gives `nil` when the host does not know the free tokens. A
  session of FoundationModelsRouter calculates them from the size of the context
  and the tokens in use. It does not know them in these two cases:
  - The profile of the model has a context size of 0 or less, and the session has
    no hard ceiling. This is an error in the profile, and the doctor of Router
    reports it.
  - The session object is gone while a background run of it continues. No model
    reads the result of that run, thus the result uses no tokens.

A host can also set a limit for one result: `TokenBudget.toolOutputLimit` of
FoundationModelsRouter. `tokensLeft()` then gives the smaller of the free tokens
and this limit. In the first case above, it gives this limit. In the second case,
it gives `nil` also with this limit, because the session object has the limit.

`wait` is not a usable global. The sandbox `wait()` is removed, because a
snippet that waits for a background run holds the model for every session on
it. The name stays only so that a call to `wait()` fails with a repair text:
return the completion token, and the result comes back as mail. The repair
text then gives the same pending text that each pending result gives.

A model asks the user a question with the `ask` tool, not with a global: a
direct tool of the session, and `tools.ask.<verb>` in a snippet. A host mounts it only when a person is present: it calls `MultiTool.Builder.withAsk(_:)`
and gives the same `AskTool` as a direct tool only when the user presence of the
session is not `.headless`. The tool has six operations. Each one is tool only.
The noun `ask` is the noun of the tool, thus the `op` of a direct call is the
verb alone (`ask({ op: "confirm", message })`), and the snippet name is the
camelCase of the verb:

| Op | Snippet call | `content` of an accept |
|---|---|---|
| `text` | `await tools.ask.text({ message, format, pattern })` | the text |
| `number` | `await tools.ask.number({ message, min, max, integer })` | the number |
| `confirm` | `await tools.ask.confirm({ message })` | `true` or `false` |
| `choose` | `await tools.ask.choose({ message, options })` | the chosen string |
| `choose many` | `await tools.ask.chooseMany({ message, options, min, max })` | the array of the chosen strings |
| `form` | `await tools.ask.form({ message, requestedSchema, sensitive })` | the object of the fields |

Each operation goes to `ToolContext.elicit`, and each question has the
`typedSource` `.model` and the `source` text `model`. Each answer is
`{ action, content, reason }`. `action` is `"accept"`,
`"decline"` or `"cancel"`. Read `action` first: `content` is `null` unless the
user accepted. `reason` is the reason of a decline or a cancel, and `null` when
there is no reason. An accept that is not a valid answer to the form becomes a
decline with a reason. Arguments that are not a question that the form can hold
give a corrective text, and no question goes to the user. `form` has no
`url`: a model has no URL flow to complete.

A wrapped tool asks with `ToolContext.current?.elicit(_:)`. When its request
has no `typedSource`, the question gets `.tool(<name of that tool>)`, also
when a snippet of `runCode` made the call. The approval question of the
`mcpServers` tool has `.tool("mcpServers")`.

A `tools.ask` call in a headless session fails with the hint
"tools.ask is not available: no user is present in this session".

This list is not documentation alone. `HardeningTests` parses it out of this
file and asserts it is set-equal to the globals the sandbox enumerates at
runtime, so a global added to the code and not to this list fails the suite.
Do not delete or reword the list items. [`docs/SECURITY.md`](SECURITY.md)
says what each one guarantees.

## Background runs and mail delivery

On a `RoutedSession`, a background call goes to the background only when it
takes longer than its settle period. A `runCode` call first waits for its
snippet for `MultiToolConfiguration.inlineSettleGrace` (default
`ToolMount.defaultInlineSettleGrace` of FoundationModelsExtras, 6 seconds).
Each other background tool of the session, for example
`tools.shell.execute`, waits for the period of `SessionConfiguration`. An
inner `tools.*` call of a snippet does not wait for a period: it always runs
to completion, so an `await` in a snippet always gives the real result. In a
snippet, `tools.shell.execute` gives an object, so `r.exitCode`, `r.output`
and `r.commandID` are values. `r.lines` is the same array as `r.output` (the
last lines of the output, each `N: text`), as `lines` is in
`tools.shell.getLines` and `tools.files.read`. `r.lineCount` is the count of
lines the command printed. `r.incompleteOutput` is there only when a part of
the output is not in the stored lines: a write failed (for example on a full
disk), the output is longer than the size limit of the store, or it has binary
content. Its text tells the cause. This does not change `r.exitCode`.
`tools.shell.getLines` and `tools.shell.grepHistory` have the same field, and a
host reads `outputLoss` of `ShellOutputChunkStream.snapshot(for:)`. That
function gives `nil` also for an output whose files do not read;
`storedSnapshot(for:)` gives `nil` only for a token with no output, and throws
for an output that does not read.

The output of each command stays in files, and no code removes them: not at the
end of a session, not after a crash. The user removes them by hand. They are in
`<store>/output/<pid>-<start>-<session>/`, where `<store>` is the
`storeDirectory` of `withShell` (the default is `.shell` in the temporary folder
of the user), or in the folder that the host gave to the call
(`ToolContext.toolOutputFolder`). A host can show their size from these
folders. The file `log` of an earlier version stays too.

`tools.shell.grepHistory` and `search shell` give the matches in pages of
`ListPaging.defaultSize` (10): `limit` is another size, with no maximum, and
the `nextCursor` of a page, sent as `cursor` with the same `pattern`,
`literal` and `commandID`, gives the next page. The cursor holds the command
and the line of the last match of the page. Output only grows at its end, so
new output between two calls does not move a page and no match comes two
times. `total` counts each match of the whole output. A `limit` below 1 and a
cursor of another search give the shared page errors (`INVALID_PAGE_SIZE`,
`INVALID_CURSOR`): `tools.shell.grepHistory` throws them, and `search shell`
gives them as a correction that starts with the code.

A stored output that cannot be read (its files were removed, or the system
refuses the read) is never an empty result. `tools.shell.getLines` and
`tools.shell.grepHistory` throw an error. They also throw for a token that no
command has, for a range with no line, and for a pattern that does not compile.
A search over all commands continues with the other commands, and
`unreadCommands` of its result names each command that it could not read, with
the reason. It throws when not one output could be read. `tools.shell.execute`
does not throw for a read after its command ended, because the command ran:
`r.output`, `r.lines`, `r.text`, `r.stdout` and `r.lineCount` are then `null`, and
`r.outputNote` tells why.

The result of `runCode` closes with each missing part and each failed read, one
time for each command, thus the model also gets it when the snippet returns only
a text or a number, when it throws, and when it reads the report of a background
run with `status(completionToken)`. A call that the snippet started and did not
await is named in the result, and the result tells the model not to run it
again.

- A call that settles in its period gives its own result, the same as a
  synchronous call. No envelope comes, and no mail comes for that run.
- A call that is still running gives a pending envelope with a
  `completionToken`. A snippet that runs longer than its period goes to the
  background as one run, and its real return value comes back later. The
  `next` text tells the model not to wait or check:
  it does other work that does not need the result, or, if there is no
  other work, it does nothing. When the run settles, Router puts its result
  into the session outbox as mail, and that mail starts the next submission
  of the session. The model continues the task from that message.

A snippet can look at a running snippet with `status()` and stop it with
`cancel(completionToken)`. A snippet cannot wait for a run. Router runs the
work of each model on one queue, and a wait inside a submission holds the
model for every session on it.

On a bare `LanguageModelSession` there is no background: the snippet runs to
its end inside the call, and no mail comes.

### Background work leases

Each piece of work that can live past the call that started it holds a
`BackgroundWork` lease in the `WorkRegistry` of the session of that call
(FoundationModelsExtras), from its start until it really ends. Thus
`WorkRegistry.hasWork`, `transitions(includingCurrent:)` and
`awaitNoWork()` tell a host when the session has no work. In a child
session, for example a subagent, the lease goes into the registry of the
child.

| Kind | Id | Start | End |
| --- | --- | --- | --- |
| `.backgroundRun` | completion token | a background run starts (run plane) | the run settles |
| `.shellCommand` | `commandID` | `tools.shell.execute` starts the command | the process ended and the report settled, also on a failure, a cancel and a time limit |
| `.innerCall` | `<runCode token>/tools.<path>` | the snippet code ended while the inner call runs | the inner call ended, also after a cancel |
| `.noticeDelivery` | completion token of the run | `notify()` or `progress()` | the notice reached the session |
| `.mcpCall` | request id | `MCPServer.call` starts | the call ended, also on an error or a cancel |

While an MCP server waits only for the answer of the user, the lease of
its call is suspended, thus the session has no work. A read of the store,
for example `tools.shell.getLines`, takes no lease. Housekeeping (an index,
a watcher, a reconnect of an MCP server) takes no lease.

## Discovery and the librarian model

`registry.makeSessionTools(selection:embedder:sample:)` mounts
`searchTools` before `runCode`. `searchTools` asks a second model, the
librarian, which tool-functions fit the task. It can also ask a model to
write a sample snippet.

The seams are plain FoundationModels and FoundationModelsExtras types:

- `selection` makes a `SelectionConfig` for the catalog ids. Its `model` is
  the librarian, an `any LanguageModel`.
- `embedder` is an `any PooledEmbedding`, for example a `PooledEmbedder`.
- `sample` is a `SampleSnippetConfig`: the `any LanguageModel` that writes the
  sample snippet, and `attemptLimit`, the count of attempts of one sample. The
  host gives the count. It has no default, because a loop with a model has no
  natural end and the library has no source for a count.

```swift
let librarian = PooledModel(ref: profile.flash.chosen)
let tools = try registry.makeSessionTools(
    selection: { _ in SelectionConfig(model: librarian) },
    embedder: PooledEmbedder(ref: profile.embedding.chosen))
```

The library makes a new `LanguageModelSession` on each model for each
prompt. A sample session gets no tools.

The librarian model must be different from the model of the calling session.
The same rule applies to the model of the sample snippet. `searchTools` is
synchronous, so its sessions run inside the open submission of the calling
session. The model pool runs the work of each model in order, and it refuses
at once a wait on the model of that open submission. With Router, give the
`flash` slot a model that is different from the `standard` slot, and give a
pooled model of `profile.flash` to the librarian.

`searchTools` does not hide a failed session. An error of the librarian is the
error of the `searchTools` call. An error of the sample session is a note
beside the signatures. When no sample passes the check in the attempts of
`SampleSnippetConfig.attemptLimit`, the note says so, with the count of the
attempts and the last failure. When the librarian and the calling session use the
same model, the `searchTools` call fails with the refusal of the generation
queue. Use a different flash model.

### A new registry in a live session

`registry.makeSessionToolsAndStaging(selection:embedder:sample:)` gives
the tools and a `RegistryStaging`. A refresher, for example the
`SurfaceRefresher` of the MCP servers, stages a rebuilt registry on it. The
session applies the staged registry before its next submission
(`submissionWillBegin()`). From that submission, `tools.*`, `help()`,
`docs()`, the search index and the descriptions of `runCode` and `graphql`
use the new registry.

- A changed description reaches the model at the next request. The SDK makes
  the tool definitions of each request from the live tools, so the host does
  no step for it. The recording of the session keeps the old description
  until a `replaceTools(_:)` call records a new tool block.
- Each changed description costs one full prefill of the history, because the
  tool definitions are at the start of the prompt. Thus the package makes the
  descriptions one time at each swap, and never at each turn.
- A swap keeps the list of the mounted tools: the same names in the same
  order. Stage a registry in the mode of the first registry. A swap does not
  add or remove `searchTools`, so a change between direct mode and discovery
  mode needs new tools from `makeSessionToolsAndStaging` and a
  `replaceTools(_:)` call.
- To add, remove or reorder the tools of a live session, the host calls
  `replaceTools(_:)` of the Router's `RoutedSession`. This package does not
  call it.

## Operation tools

An `OperationTool` from the Extras `Operations` module holds many operations
behind one `call`. The payload of that call carries an `op` string, and the
string selects the operation. You mount such a tool as you mount a plain tool:
with `addTool`, with `addGroup(named:_:)`, or inside a `Capability`. No new
builder method is necessary.

`MultiTool` expands the tool into one verb for each operation. Each verb renders
at `tools.<toolName>.<verb>`, with the model name of the operation
(`ModelOperationName` of Extras), the same name as the `op` choice of the tool.
When the noun of the operation is the noun of the tool, in either number, the
name is the verb alone: `tag note` in the tool `notes` is `tools.notes.tag`.
Else the name has the verb and the noun: `read inbox` in the tool `sessions` is
`tools.sessions.readInbox`. When two operations of one tool get the same name,
each one keeps the verb and the noun. Another spelling of the name is not an
alias: `tools.sessions.listSessions` and `tools.sessions.tagSession` get the
unknown-name answer, which names the search. A verb synonym of the noun table
stays a name of its verb, with the noun: `tools.sessions.checkSession` is
`tools.sessions.show`, and `tools.sessions.renameSession` is
`tools.sessions.edit`. The notes fixture in
`Tests/FoundationModelsMultitoolTests/Fixtures/OperationToolFixtures.swift` has
five operations, and they render as these five declarations:

```ts
declare function add(args: { title: string; body?: string; tags?: string[] }): Promise<object>;
declare function get(args: { id: string }): Promise<object>;
declare function list(args: { tag?: string }): Promise<object>;
declare function delete(args: { id: string }): Promise<object>;
declare function tag(args: { id: string; tag: string; priority?: "low" | "medium" | "high" }): Promise<object>;
```

These are the rules of the surface:

- A verb takes the other names of its arguments from the alias table of the
  noun of its operation, as the operation tool does: for example
  `tools.sessions.export({ filepath: "notes/x.md" })` writes
  `notes/x.md`, and `tools.mcpServers.add({ cmd })` gives the
  `command`. The verbs of the package read their tables too: `tools.shell.execute`
  takes `cwd`, `dir`, `directory`, `workdir`, `workingdir` and `cd` for
  `workingDirectory`, and `cmd`, `script` and `commandline` for `command`.
- A name that is an alias of two parameters that the call does not give
  stops the call before the tool runs, with a corrective that names them:
  "dir can mean path or workingDirectory; give one of them." When the call
  gives one of the two, the name is the other one.
- Each verb shows only its own fields, and each required mark is true for that
  operation. The `op` field does not appear. The fused form `tools.notes({op})`
  is not mounted, and a call on it is a `TypeError` in the snippet.
- A result is a parsed JSON value, declared `Promise<object>`. The surface does
  not know the fields of the result, so a snippet reads them as it reads any
  JSON. A refusal is a thrown error, and the snippet can catch it.
- Inside a group or a capability, the verbs flatten into that noun. The verbs
  of the fixture under `addGroup(named: "code", [notes])` render at
  `tools.code.<verb>`, with no `notes` level. Two operation tools in one group
  that share an op string are a build error at `buildRegistry()`.

The snippet below lists the notes, keeps the notes whose body names Friday, and
tags each one. The declared type `object` says nothing about the shape of the
list. `TypedMockDryRun` mocks a `.json` result as a value that reads as an
object and as an array, so the snippet reads the list as an array, and the dry
run accepts it over the verbs above. A sample snippet from `searchTools` can
have the same shape:

```js
const notes = await tools.notes.list({});
const hits = notes.filter((note) => note.body.includes("Friday"));
for (const note of hits) {
  await tools.notes.tag({ id: note.id, tag: "due" });
}
return hits.map((note) => note.id);
```

`ReadmeOperationSectionTests` reads this section. Each `declare function` line
above must be a line of
