// `MultiTool+ForgivingBindings` — the preamble line that makes the `tools.*`
// object forgive the plain mistakes of a model ("Postel's rule": be liberal
// in what you accept). SWE-bench runs bench24-1023 and bench24-1023b are the
// evidence; each mistake below cost the model a failed snippet.
//
// Two things happen on that one line, after every real binding is in place:
//
// 1. **The result of a files verb also acts as its main value.** A model
//    wrote `(await tools.files.read({ path })).slice(0, 2000)`, treating the
//    result as the text, and `(await tools.files.glob({ pattern })).slice(0,
//    40)`, treating it as the list. The result keeps its fields, and a name
//    it does not have reads from the text (`files.read`) or from the list of
//    its page (`files.search`, `files.list`). Each name entry of a list
//    result is a `String` object with a `name`, thus `e.name` and `e.endsWith("/")`
//    both work, and it still serializes as the plain string. A field name the
//    model guessed for that value answers it too, unless the result has a
//    real field of that name: `content`, `text`, `body`, `data` give the text
//    (`tox.content.slice(0, 1500)`, bench24-1023b django__django-14238), and
//    `items`, `results`, `entries`, `files`, `matches` give the list. A
//    `shell.run` result answers `stdout`, `out`, `text` (its output as
//    one string, without the `N: ` of each line), `stderr` (`""`: the shell
//    merges the two streams), `code`, `returncode`, `exit` (its `exitCode`),
//    and `ok`, `success` (django__django-14534: `r.stdout.slice(-3000)`).
//    A `shell.run` call with a `commandID` and no command reads the stored
//    output of that command through `shell.read`, with its `start` and `end`
//    (or `from`/`to`, `offset`/`limit`), and the result has a note that says
//    so (default24b django__django-14155: `tools.shell.run({ op: "read",
//    commandID, start: 1, end: 60 })` failed the snippet on `command`).
//    Its `output` is the list of every line the command printed, as raw
//    text, and its `lines` the same lines as `N: text`, read from the whole
//    stored output that `Execute.wholeOutputField` carries; the report it
//    serializes keeps the 32-line tail (checked24 django__django-13710:
//    `r.output.filter(l => /^FAIL:/.test(l))` found nothing in the tail, and
//    the model ran the full suite 9 times). `includes` and `indexOf` also
//    find a line by its `N: text`. An output-size argument the verb does not
//    have (`maxOutputChars`, `maxLines`, ...) adds a note that says so. Each
//    string method an array
//    lacks (`trim`, `split`, `match`, ...) and `toString` work on that same
//    one string (noqueue24 django__django-14752: `r1.output.split is not a
//    function`). A method an array has (`slice`, `includes`, `join`, ...)
//    stays the array method: `output.slice(-15)` is the last 15 lines.
//    A list field that is `null` (a search on no match, or on a path that
//    is not there, beside its `correction`) reads as `[]`
//    (django__django-14608: `r2.matches.map(...)`), and each item of a list
//    result answers the names the other verbs use: `file`, `filePath`,
//    `path` (and that path, a plain string, answers `.path` and `.filePath`
//    as itself, so `i.file.path.includes(...)` works: live
//    django__django-14997, five failures in a row; only a path read from an
//    item answers, like the line numbers below); `line`, `startLine`,
//    `lineNumber`; and `source`, `code`,
//    `body`, `snippet` for its `text`, and `lines` as a one-item list of
//    `{ number, line, text }` (noqueue24 django__django-14411:
//    `res.files.map(f => f.lines.map(...))`). A list result read as one item
//    answers from its first item (noqueue24 django__django-13447:
//    `s.text.slice(...)` on a `getSymbol` result), and an empty list answers
//    `undefined` there, as before. The `line` of an item that has a `text`
//    stays a plain number, and a string method called on a line number the
//    snippet read (`slice`, `trim`, `split`, ... on `Number.prototype`) reads
//    its text; on a number read with two texts (one line number in two
//    files), or on any other number, it reads the digits (forgive24
//    django__django-13447: `m.line.slice(0, 110)` on a `files.grep` match;
//    a Number object broke `===`, `typeof`, and Set keys). An item with only an LSP
//    `range` answers `line`, `startLine` from `range.start.line` and
//    `endLine` from `range.end.line`, as they are: every line and column of
//    the `code` tool is 1-based since FoundationModelsCodeContext 223732b,
//    the same as the `line` of `files.search` and the lines of `files.read`,
//    thus one convention holds across all groups and nothing adds or
//    subtracts 1. The list-shaped verbs (`files.search`, `files.list`,
//    `code.search`, `code.searchSymbols`, `code.detectProjects`) act as
//    their list too (django__django-14752: `refs.map(...)`). A list verb
//    that answers a corrective text acts as an empty list with that text as
//    `correction`, and still serializes as the text.
// 2. **A name that is not there finds the verb it means.** A made-up name
//    runs only a verb that reads (see 3). `tools` and each
//    group are `Proxy` objects: a missing name is read in any letter case
//    with `_` and `-` ignored, then through ``VerbSynonyms`` (`files.find`
//    → `files.search`; the verbs that each catalog noun has, such as
//    `files.add`, only in their group), and at the top a bare verb that one group holds
//    (`tools.grep`), or a synonym (`tools.ls` → `files.list`), resolves to
//    that verb. The old names `files.glob` and `files.grep` run
//    `files.search` with the meaning of their arguments: the `pattern` of
//    `glob` is the name pattern (`glob`) of the search, and a single string
//    is the name pattern of `glob` and the text pattern of `grep`. In a
//    group, a made-up name that holds the name of one verb that reads
//    (`listEntries` ⊃ `list`) calls it (see `containedVerbPaths`).
//    A shell verb (`run`, `exec`, ...) under another group, or under a
//    group a model makes up for running code (`tools.code.run`, noturn24
//    django__django-13964), gets the correction that names `shell.run`;
//    `docs` and `help` at the top are the `docs` global, and in a group give the docs of the group
//    (noturn24 django__django-14730: `tools.docs("files")`). `files.exists`,
//    `isFile`, `isDir` answer `true` or `false`, and `files.stat` answers
//    `{ path, exists, isFile, isDirectory }`, read from `files.list` of the
//    parent folder (forgive24 django__django-13447).
//    A made-up group name for the files (`fs`, `fileSystem`, `file`) is the
//    `files` group, at the top and under any group (kanban24
//    django__django-13447: `const fs = await tools.code_context.fs`, a
//    group of the run that is now `code`), and a
//    files read verb (`read`, `list`, `search`), its synonym, or a made-up
//    name that holds one of them (`readFile`), under another group calls
//    that files verb (kanban24 django__django-14017:
//    `tools.code_context.readFile`, now `tools.code.readFile`). A made-up
//    name that holds a verb of its own group calls that verb first
//    (`tools.web.readPage` is `web.read`, not `files.read`), except the
//    long form, the verb and the name of the group (`readSession` in
//    `sessions`), which is no alias. A verb that reads,
//    under a made-up group, calls the verb its name means:
//    `tools.search.grep` is `files.search`, not
//    `web.search` (dotask24 django__django-14534). A verb that two groups
//    have (`search` of `files` and of `web`) is no function at the top: its
//    call throws an error that names the groups.
//    A `files.edit` call with the pairs of an edit (`edits: [{ oldText,
//    newText }]`, or one `old_string`, `new_string` pair) and no `patch`
//    text runs with them as `find` and `replace` (dotask24
//    django__django-13447 seq 738: `Tool "patch" is missing its required
//    argument "patch"`). These shapes and the questions about a path read the
//    spellings of a parameter with the reader of a call
//    (``MultiTool/makeReadArgumentsHostFunction(for:)``), so two names with
//    different values give the same conflict.
//    A name that nothing answers is still `undefined`, thus the
//    snippet fails the way it did before and `UnknownToolHint` answers it.
// 3. **A made-up name never runs a verb that changes something** (card
//    ^52me0f9). The names that run each verb are its own name in any letter
//    case, with `_` and `-` ignored, its own name at the top when one group
//    holds it, and its declared names (``VerbSynonyms``, and the command
//    table of the shell in `tools.shell` and at the top). Each other name
//    that the rules of 2 resolve is made up: a name that holds a verb, a
//    shell word in another group, a made-up group, a group under a group, a
//    verb under a verb. It runs the verb only when the verb reads (its
//    operation declares that it is read-only). Else it is a function that
//    throws a correction that names the near verb, and nothing runs.
//
// The line is one line on purpose: each preamble line moves the line numbers
// of the snippet that the model reads (see `makePreamble`).

import Foundation
import FoundationModelsExtras
import Operations

extension MultiTool {

    /// How a result of one verb also acts as its main value.
    ///
    /// A verb answers a page `{ items: [...] }`, and the model writes both
    /// `page.items.filter(...)` and `page.filter(...)` (SWE-bench run
    /// bench24-1023b). A path that a surface does not hold is skipped.
    private static let resultShapes: [String: String] = [
        "files.read": "text",
        "files.search": "items",
        "files.list": "items",
        // The `code` noun tool of FoundationModelsCodeContext, whose three
        // operations are its only snippet verbs: each one answers a standard
        // page, whose list is `items` (django__django-14752: `refs.map(...)`).
        "code.search": "items",
        "code.searchSymbols": "items",
        "code.detectProjects": "items",
        // django__django-14534: `r.stdout.slice(-3000)`, see `asShell`.
        "shell.run": "shell",
    ]

    /// The group names a model makes up, each with the real group it means.
    ///
    /// dotask24 django__django-13447 seq 43: `tools.fs.list(...)`; kanban24
    /// django__django-13447 seq 472: `tools.fs.readFile(...)`. Each name is
    /// lowercase with no `_` or `-`.
    private static let groupAliases: [String: String] = [
        "fs": "files", "filesystem": "files", "file": "files",
    ]

    /// The JS source of a JSON value, with the keys of each object in order.
    ///
    /// - Parameters:
    ///   - value: The JSON object or array.
    ///   - fallback: The source for a value that JSON cannot have.
    /// - Returns: The source.
    static func jsonSource(of value: Any, fallback: String) -> String {
        guard JSONSerialization.isValidJSONObject(value),
            let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        else { return fallback }
        return String(decoding: data, as: UTF8.self)
    }

    /// The JS object, as source, that maps each bound synonym to its paths,
    /// in table order: one name can mean a verb of each group.
    ///
    /// - Parameter names: The names of a row: the names that bind in each
    ///   place, or the names that bind only in the group of the row.
    /// - Returns: The source.
    private static func synonymTableSource(of names: KeyPath<VerbSynonym, Set<String>>) -> String {
        var table: [String: [String]] = [:]
        for row in VerbSynonyms.rows where row.binds {
            for verb in row[keyPath: names] {
                table[OperationKeys.normalized(verb), default: []].append(row.path)
            }
        }
        return jsonSource(of: table, fallback: "{}")
    }

    /// The JS array, as source, of a parameter of the noun `file` and its
    /// aliases, in the form that the JS compares.
    ///
    /// - Parameter parameter: The parameter.
    /// - Returns: The source.
    private static func fileParameterSource(of parameter: String) -> String {
        let names = [parameter] + (FileNames.file.parameters[parameter] ?? [])
        return jsonSource(of: names.map(OperationKeys.normalized), fallback: "[]")
    }

    /// The flat global that reads the spellings of the arguments of one verb
    /// for the forgiving bindings. The preamble keeps it in a local constant
    /// and deletes the global, so the global surface of the sandbox does not
    /// change (`HardeningTests` enumerates that set).
    private static let readArgumentsHostName = "__readArguments"

    /// The field of the answer of ``readArgumentsHostName`` that holds the
    /// read arguments.
    private static let argumentsField = "arguments"

    /// The field of the answer of ``readArgumentsHostName`` that holds the
    /// text of a conflict.
    private static let conflictField = "conflict"

    /// The host function of ``readArgumentsHostName``: `(path, object)` reads
    /// the object with the names of the parameters of the verb at `path`, as
    /// `ToolInvoker.renamingArguments(_:for:)` reads them for a call. So the
    /// questions about a path and the edit shapes of the preamble read the
    /// spellings with the one rule of a call. It runs no tool, thus no check
    /// of the host sees it.
    ///
    /// The answer is an object: the read arguments under ``argumentsField``
    /// (the object unchanged for a path with no verb), or the text of two names
    /// of one parameter with different values under ``conflictField``. The
    /// preamble throws that text, with no name of this global in it.
    ///
    /// - Parameter registry: The registry of the verbs of the run.
    /// - Returns: The host function.
    static func makeReadArgumentsHostFunction(for registry: Registry) -> HostFunction {
        HostFunction(name: readArgumentsHostName) { arguments in
            guard arguments.count > 1, case .string(let path) = arguments[0] else {
                return .null
            }
            guard let tool = registry.tools[path] else {
                return .object([argumentsField: arguments[1]])
            }
            do {
                let read = try ToolInvoker.renamingArguments(
                    ArgumentMarshaler.marshalArguments(arguments[1]), for: tool)
                let value = try JSONDecoder().decode(InterpreterValue.self, from: Data(read.jsonString.utf8))
                return .object([argumentsField: value])
            } catch let conflict as ToolInvokerError {
                return .object([conflictField: .string(conflict.message)])
            }
        }
    }

    /// The verbs a made-up name that holds their name, or a synonym of it,
    /// calls: `files.listEntries` → `files.list` (bench24-1023b,
    /// django__django-14382). Only verbs that read are here, thus a name such
    /// as `files.deleteAllFiles` never runs anything. The two search verbs
    /// of the `code` tool are here too (django__django-14411:
    /// `searchSymbolByName` → `searchSymbols`).
    private static let containedVerbPaths: [String] = [
        "files.read", "files.list", "files.search", "code.searchSymbols", "code.search",
    ]

    /// The JS object, as source, that maps each name of
    /// ``VerbSynonyms/containedVerbMinimumLength`` or more letters of a
    /// ``containedVerbPaths`` verb (the verb and its synonyms) to its paths.
    private static var containedTableSource: String {
        var table: [String: [String]] = [:]
        for path in containedVerbPaths {
            let verb = String(path.split(separator: ".").last ?? "")
            let row = VerbSynonyms.rows.first { $0.path == path }
            let names = [verb] + (row.map { $0.verbs.subtracting($0.wholeVerbs).sorted() } ?? [])
            let keys = Set(names.map(OperationKeys.normalized))
            for name in keys.sorted() where name.count >= VerbSynonyms.containedVerbMinimumLength {
                table[name, default: []].append(path)
            }
        }
        return jsonSource(of: table, fallback: "{}")
    }

    /// The paths of the verbs that read: each operation that declares that
    /// it is read-only, and the search of the tools (``searchToolsPath``) when
    /// no tool of the host has that path. A made-up name calls only these. A
    /// tool that is no operation does not tell what it does, so it is not
    /// here.
    ///
    /// - Parameter registry: The registry of the verbs of the run.
    /// - Returns: The paths, in order.
    private static func readPaths(in registry: Registry) -> [String] {
        let operations = registry.tools.filter { _, tool in
            (tool as? any SingleOperationTool)?.operation.isReadOnly == true
        }
        let search = registry.tools[searchToolsPath] == nil ? [searchToolsPath] : []
        return (Array(operations.keys) + search).sorted()
    }

    /// The JS array, as source, of the names of the command table of the shell
    /// for the verb that runs a command, in the form that the JS compares:
    /// declared names, which run the command in `tools.shell` and with no
    /// group.
    private static var commandNamesSource: String {
        let names = ShellNames.command.verbs[ShellNames.executeVerb] ?? []
        return jsonSource(of: names.map(OperationKeys.normalized), fallback: "[]")
    }

    /// The JS array, as source, of the names of the command argument of `shell.run`, in the form that the JS
    /// compares: `command` and its aliases.
    private static var commandArgumentNamesSource: String {
        let names = ["command"] + (ShellNames.command.parameters["command"] ?? [])
        return jsonSource(of: names.map(OperationKeys.normalized), fallback: "[]")
    }

    /// The preamble line of the forgiving bindings — see the file comment.
    ///
    /// It must run after every `tools.*` assignment, because it wraps the
    /// verbs that are there and puts a `Proxy` in front of each group.
    ///
    /// - Parameter registry: The registry of the verbs of the run.
    /// - Returns: The line.
    static func forgivingBindingsLine(for registry: Registry) -> String {
        return """
            (function () { \
            const reading = new Set(\(jsonSource(of: readPaths(in: registry), fallback: "[]"))); \
            const commandNames = \(commandNamesSource); \
            const synonyms = \(synonymTableSource(of: \.verbs)); \
            const groupSynonyms = \(synonymTableSource(of: \.groupVerbs)); const shapes = \(jsonSource(of: resultShapes, fallback: "{}")); const contained = \(containedTableSource); \
            const norm = (k) => String(k).toLowerCase().replace(/[_-]/g, ""); \
            const tag = /^\\d+: /; \
            const textNames = ["content", "text", "body", "data"]; \
            const listNames = ["items", "results", "entries", "files", "matches", "hits", "symbols", "references", "locations"]; \
            const numberedLines = (lines) => lines.length > 0 && lines.every((l, i) => { const m = tag.exec(String(l)); const first = tag.exec(String(lines[0])); \
            return m !== null && Number(m[0].slice(0, -2)) === Number(first[0].slice(0, -2)) + i; }); \
            const asksPlain = (args) => { const a = args[0]; return Boolean(a) && typeof a === "object" && Object.keys(a).some((k) => norm(k) === "format" && String(a[k]).toLowerCase() === "plain"); }; \
            const textOf = (v, plain) => { if (!v || typeof v !== "object") { return String(v); } \
            if (Array.isArray(v.lines) && (v.lines.length > 0 || !v.correction)) { const strip = !plain && numberedLines(v.lines); return v.lines.map((l) => (strip ? String(l).replace(tag, "") : String(l))).join("\\n"); } \
            return v.correction ? String(v.correction) : ""; }; \
            const isIndex = (k) => typeof k === "string" && /^\\d+$/.test(k); \
            const asText = (v, plain) => { if (!v || typeof v !== "object") { return v; } let text; const t = () => (text === undefined ? (text = textOf(v, plain)) : text); \
            return new Proxy(v, { get(target, k) { \
            if (k === Symbol.toPrimitive) { return () => t(); } \
            if (k === "toString" || k === "valueOf") { return () => t(); } \
            if (Reflect.has(target, k)) { return Reflect.get(target, k); } \
            if (textNames.includes(k)) { return t(); } \
            if (k === "length") { return t().length; } \
            if (isIndex(k)) { return t()[k]; } \
            const m = String.prototype[k]; if (typeof m === "function") { return m.bind(t()); } \
            return undefined; } }); }; \
            const sameString = (a, b) => a !== null && a !== undefined && b !== null && b !== undefined && String(a) === String(b); \
            const named = (list) => { const out = list.map((e) => { if (typeof e !== "string") { return e; } const s = new String(e); \
            Object.defineProperty(s, "name", { value: e.endsWith("/") ? e.slice(0, -1) : e }); \
            Object.defineProperty(s, "isDirectory", { value: e.endsWith("/") }); return s; }); \
            Object.defineProperty(out, "includes", { value: (x) => out.some((e) => sameString(e, x)) }); \
            Object.defineProperty(out, "indexOf", { value: (x) => out.findIndex((e) => sameString(e, x)) }); return out; }; \
            const matchNames = { file: "file", filepath: "file", path: "file", filename: "file", line: "line", startline: "line", lineno: "line", linenumber: "line", endline: "end", text: "text", content: "text", linetext: "text", source: "text", code: "text", body: "text", snippet: "text" }; \
            const matchFields = { file: ["file", "filePath", "path"], line: ["line", "startLine", "lineNumber"], end: ["endLine"], text: ["text", "content"] }; \
            const rangeLine = (target, kind) => { const r = target.range; const p = r && typeof r === "object" ? (kind === "line" ? r.start : kind === "end" ? r.end : undefined) : undefined; \
            return p && typeof p.line === "number" ? p.line : undefined; }; \
            const lineTexts = new Map(); const clash = {}; const itemFiles = new Set(); \
            const noteFile = (v) => { if (typeof v === "string") { itemFiles.add(v); } return v; }; \
            for (const name of ["path", "filePath"]) { if (!(name in String.prototype)) { Object.defineProperty(String.prototype, name, { configurable: true, \
            get() { const s = String(this); return itemFiles.has(s) ? s : undefined; } }); } } \
            const noteLine = (n, text) => { const seen = lineTexts.get(n); lineTexts.set(n, seen === undefined || seen === text ? text : clash); return n; }; \
            for (const name of ["slice", "substring", "substr", "trim", "trimStart", "trimEnd", "split", "startsWith", "endsWith", "includes", "indexOf", "lastIndexOf", "match", "matchAll", "replace", "replaceAll", "toLowerCase", "toUpperCase", "padStart", "padEnd", "search", "charAt", "charCodeAt", "at", "repeat", "concat", "normalize"]) { \
            if (!(name in Number.prototype)) { Object.defineProperty(Number.prototype, name, { configurable: true, writable: true, value: function (...args) { \
            const n = Number(this); const t = lineTexts.get(n); return String.prototype[name].apply(typeof t === "string" ? t : String(n), args); } }); } } \
            const aliased = (m) => (!m || typeof m !== "object" ? m : new Proxy(m, { get(target, k) { \
            if (k === "line" && typeof target.line === "number" && typeof target.text === "string") { return noteLine(target.line, target.text); } \
            if (typeof k !== "string") { return Reflect.get(target, k); } \
            if (Reflect.has(target, k)) { const own = Reflect.get(target, k); return matchNames[norm(k)] === "file" ? noteFile(own) : own; } \
            const field = (kind) => { const real = kind && matchFields[kind].find((n) => Reflect.has(target, n)); return real ? target[real] : rangeLine(target, kind); }; \
            if (norm(k) === "lines") { const line = field("line"); const text = field("text"); \
            return line === undefined && text === undefined ? undefined : [aliased({ number: line, line, text })]; } \
            const kind = matchNames[norm(k)]; return kind === "file" ? noteFile(field(kind)) : field(kind); } })); \
            const asArray = (v, field) => { if (!v || typeof v !== "object") { return v; } \
            const names = Array.isArray(v[field]) && v[field].length > 0 && v[field].every((e) => typeof e === "string"); \
            if (names) { v[field] = named(v[field]); } else if (Array.isArray(v[field])) { v[field] = v[field].map(aliased); } \
            const list = () => { const a = v[field]; if (Array.isArray(a)) { return a; } \
            const other = listNames.find((n) => Array.isArray(v[n])); return other ? v[other] : []; }; \
            return new Proxy(v, { get(target, k) { \
            if (Reflect.has(target, k)) { const real = Reflect.get(target, k); \
            return (real === null || real === undefined) && (k === field || listNames.includes(k)) ? list() : real; } \
            const a = list(); \
            if (listNames.includes(k)) { return a; } \
            if (k === "length") { return a.length; } \
            if (k === Symbol.iterator) { return a[Symbol.iterator].bind(a); } \
            if (isIndex(k)) { return a[k]; } \
            const m = a[k]; if (typeof m === "function") { return m.bind(a); } \
            if (typeof k === "string" && !names && a[0] && typeof a[0] === "object") { return a[0][k]; } \
            return undefined; } }); }; \
            const shellNames = { stdout: "text", out: "text", text: "text", stderr: "stderr", code: "code", returncode: "code", exit: "code", exitstatus: "code", ok: "ok", success: "ok" }; \
            const outputLimitNames = ["maxoutputchars", "maxoutput", "maxchars", "maxlines", "maxoutputlines", "outputlimit", "limit", "maxbytes", "maxoutputbytes"]; \
            const asShell = (v, args) => { if (!v || typeof v !== "object") { return v; } \
            const whole = Array.isArray(v.\(Execute.wholeOutputField)) ? v.\(Execute.wholeOutputField) : undefined; delete v.\(Execute.wholeOutputField); \
            const a0 = args && args[0]; const limitKeys = a0 && typeof a0 === "object" ? Object.keys(a0).filter((k) => outputLimitNames.includes(norm(k))) : []; \
            if (limitKeys.length > 0) { v.notes = [...(Array.isArray(v.notes) ? v.notes : []), \
            `${limitKeys.join(", ")} is not an argument of shell.run and was ignored. In the snippet, r.output holds the whole output as raw lines; filter it there, and return what you found.`]; } \
            const raw = whole || (Array.isArray(v.output) ? v.output : []).map((l) => String(l).replace(/^\\d+: /, "")); \
            const firstNumber = typeof v.lineCount === "number" ? v.lineCount - raw.length + 1 : 1; \
            const numbered = whole ? whole.map((l, i) => `${firstNumber + i}: ${l}`) : v.lines; \
            const hasOutput = Boolean(whole) || Array.isArray(v.output); \
            const text = () => hasOutput ? raw.join("\\n") : null; \
            const output = (a) => new Proxy(a, { get(lines, k) { \
            if (k === Symbol.toPrimitive) { return () => text(); } \
            if (typeof k === "string" && typeof String.prototype[k] === "function" && (k === "toString" || !(k in lines))) { return String.prototype[k].bind(text()); } \
            if ((k === "includes" || k === "indexOf") && Array.isArray(numbered)) { return (x) => { const i = lines.indexOf(x); const j = i >= 0 ? i : numbered.indexOf(x); return k === "includes" ? j >= 0 : j; }; } \
            return Reflect.get(lines, k); } }); \
            return new Proxy(v, { get(target, k) { \
            if (k === "toJSON" && whole) { return () => target; } \
            if (k === "output" && Array.isArray(target.output)) { return output(raw); } \
            if (k === "lines" && Array.isArray(numbered)) { return numbered; } \
            if (typeof k !== "string" || Reflect.has(target, k)) { return Reflect.get(target, k); } \
            const kind = shellNames[norm(k)]; \
            if (kind === "text") { return text(); } \
            if (kind === "stderr") { return hasOutput ? "" : null; } \
            if (kind === "code") { return target.exitCode; } \
            if (kind === "ok") { return target.exitCode === undefined ? undefined : target.exitCode === 0; } \
            return undefined; } }); }; \
            const fromText = (v, kind) => { const o = { [kind]: [], correction: v }; \
            Object.defineProperty(o, "toJSON", { value: () => v }); Object.defineProperty(o, "toString", { value: () => v }); return o; }; \
            const commandArgumentNames = \(commandArgumentNamesSource); \
            const commandIDNames = ["commandid", "cmdid", "outputid", "runid"]; \
            const readInstead = (g, args) => { const a0 = args && args[0]; \
            if (!a0 || typeof a0 !== "object" || Array.isArray(a0)) { return undefined; } \
            const keys = Object.keys(a0); const read = tools[g] && tools[g].read; \
            if (typeof read !== "function" || keys.some((k) => commandArgumentNames.includes(norm(k)))) { return undefined; } \
            const idKey = keys.find((k) => commandIDNames.includes(norm(k))); if (idKey === undefined) { return undefined; } \
            const pick = (names) => { const k = keys.find((x) => names.includes(norm(x))); return k === undefined ? undefined : a0[k]; }; \
            let start = pick(["start", "from", "startline", "first", "begin"]); let end = pick(["end", "to", "endline", "last", "stop"]); \
            const offset = pick(["offset", "skip"]); const limit = pick(["limit", "count", "maxlines", "lines"]); \
            if (start === undefined && typeof offset === "number") { start = offset + 1; } \
            if (end === undefined && typeof limit === "number") { end = (typeof start === "number" ? start : 1) + limit - 1; } \
            const readArgs = { commandID: a0[idKey] }; if (start !== undefined) { readArgs.start = start; } if (end !== undefined) { readArgs.end = end; } \
            const note = `shell.run got a commandID and no command, so it read the stored output of that command with shell.read(${JSON.stringify(readArgs)}). To read the output of a command, call tools.shell.read({ commandID, start, end }).`; \
            return Promise.resolve(read(readArgs)).then((r) => { \
            if (r && typeof r === "object") { r.notes = [...(Array.isArray(r.notes) ? r.notes : []), note]; return r; } \
            return typeof r === "string" ? `${r}\\n${note}` : r; }); }; \
            const shaped = (fn, shape) => function (...args) { const pending = fn(...args); \
            return new Proxy(Object.create(Object.getPrototypeOf(pending)), { get(_, k) { \
            if (k === "then") { return (onFulfilled, onRejected) => pending.then((v) => { const s = shape(v); return typeof onFulfilled === "function" ? onFulfilled(s) : s; }, onRejected); } \
            return Reflect.get(pending, k); } }); }; \
            for (const path of Object.keys(shapes)) { const [g, verb] = path.split("."); \
            if (tools[g] && typeof tools[g][verb] === "function") { const kind = shapes[path]; \
            const fn = tools[g][verb]; \
            tools[g][verb] = kind === "shell" ? function (...args) { const routed = readInstead(g, args); if (routed) { return routed; } return shaped(fn, (v) => asShell(v, args))(...args); } : kind === "text" ? function (...args) { return shaped(fn, (v) => asText(v, asksPlain(args)))(...args); } : shaped(fn, (v) => asArray(typeof v === "string" ? fromText(v, kind) : v, kind)); } } \
            const readHost = globalThis.\(readArgumentsHostName); delete globalThis.\(readArgumentsHostName); \
            const readArguments = (path, a) => { const r = readHost(path, a); \
            if (r.\(conflictField) !== undefined) { throw new Error(r.\(conflictField)); } return r.\(argumentsField); }; \
            const oldNames = \(fileParameterSource(of: FileNames.findParameter)); \
            const newNames = \(fileParameterSource(of: FileNames.replaceParameter)); \
            const isArguments = (a) => Boolean(a) && typeof a === "object" && !Array.isArray(a); \
            const pairOf = (e) => { if (!isArguments(e)) { return undefined; } const r = readArguments("files.edit", e); \
            return typeof r.find === "string" && typeof r.replace === "string" ? r : undefined; }; \
            const editListKey = (a) => ["edits", "changes", "replacements"].find((n) => Array.isArray(a[n])); \
            const editShape = (a) => { const listKey = isArguments(a) ? editListKey(a) : undefined; if (!listKey) { return undefined; } \
            const find = []; const replace = []; \
            for (const e of a[listKey]) { const pair = pairOf(e); if (!pair) { return undefined; } find.push(pair.find); replace.push(pair.replace); } \
            const rest = {}; for (const k of Object.keys(a)) { if (k !== listKey && !oldNames.includes(norm(k)) && !newNames.includes(norm(k))) { rest[k] = a[k]; } } \
            return { ...rest, find, replace }; }; \
            if (tools.files && typeof tools.files.edit === "function") { \
            const edit = tools.files.edit; \
            tools.files.edit = function (a, ...rest) { const e = isArguments(a) && !Array.isArray(a.find) && typeof a.patch !== "string" && typeof a.diff !== "string" ? editShape(a) : undefined; return edit(e || a, ...rest); }; } \
            if (tools.files && typeof tools.files.search === "function") { \
            const search = tools.files.search; \
            const asSearch = (key) => function (a, ...rest) { if (typeof a === "string") { return search({ [key]: a }, ...rest); } \
            if (key === "glob" && isArguments(a) && a.glob === undefined && typeof a.pattern === "string") { \
            const { pattern, ...others } = a; return search({ ...others, glob: pattern }, ...rest); } \
            return search(a, ...rest); }; \
            for (const [name, key] of [["glob", "glob"], ["grep", "pattern"]]) { \
            Object.defineProperty(tools.files, name, { value: asSearch(key), enumerable: false, configurable: true, writable: true }); } } \
            const isGroup = (v) => v !== null && (typeof v === "object" || (typeof v === "function" && v[\(rootToolMark)] === true)); \
            const groups = Object.keys(tools).filter((g) => isGroup(tools[g])); \
            const shellVerbs = ["run", "exec", "execute", "runcommand", "command", "sh", "bash", "shell", "cmd", "system", "spawn", "terminal"]; \
            const docNames = ["docs", "doc", "help", "documentation", "apidocs"]; \
            const shellGroupNames = ["code", "console", "os", "process", "subprocess", "cli", "runtime", "sandbox", "workspace"]; \
            const base = tools; \
            const groupAliases = \(jsonSource(of: groupAliases, fallback: "{}")); \
            const groupNamed = (n) => { const g = groups.find((x) => norm(x) === n) || groupAliases[n]; return g && isGroup(base[g]) ? g : undefined; }; \
            const readers = ["read", "list", "search"]; \
            const shellExecute = () => (isGroup(base.shell) && Reflect.has(base.shell, "run") && typeof base.shell.run === "function" ? base.shell.run : undefined); \
            const readFns = new WeakSet(); const refusals = new WeakSet(); const pathOfFn = new WeakMap(); \
            const marked = (f) => { readFns.add(f); return f; }; \
            const bound = (f, path) => { pathOfFn.set(f, path); if (reading.has(path)) { readFns.add(f); } }; \
            for (const name of Object.keys(tools)) { if (typeof tools[name] === "function" && !isGroup(tools[name])) { bound(tools[name], name); } } \
            for (const g of groups) { for (const verb of Object.getOwnPropertyNames(tools[g])) { if (typeof tools[g][verb] === "function") { bound(tools[g][verb], g + "." + verb); } } } \
            if (tools.files && typeof tools.files.search === "function") { for (const name of ["glob", "grep"]) { bound(tools.files[name], "files.search"); } } \
            if (typeof globalThis.docs === "function") { marked(globalThis.docs); } \
            const refused = (name, near) => { const f = () => { throw new TypeError(`tools.${name} is not a verb. A made-up name runs only a verb that reads, thus nothing ran. Near verbs: ${near.map((p) => "tools." + p).join(", ")}. Call one of them by its name.`); }; refusals.add(f); return f; }; \
            const onlyReading = (name, f) => (readFns.has(f) || refusals.has(f) ? f : refused(name, [pathOfFn.get(f)])); \
            const refusedShell = (name) => refused(name, ["shell.run"]); \
            const readView = (name, group) => new Proxy(group, { get(target, k) { const v = Reflect.get(target, k); \
            return typeof k === "string" && typeof v === "function" && !(k in Object.prototype) ? onlyReading(name + "." + k, v) : v; } }); \
            const docsOf = (name) => marked((n) => globalThis.docs(n === undefined ? name : n)); \
            const statNames = { exists: "exists", fileexists: "exists", pathexists: "exists", isfile: "isFile", isdir: "isDirectory", isdirectory: "isDirectory", isfolder: "isDirectory", stat: "stat", lstat: "stat" }; \
            const statVerb = (files, kind) => marked(async function (a) { \
            const p = typeof a === "string" ? a : isArguments(a) ? readArguments("files.list", a).path : undefined; \
            if (typeof p !== "string") { throw new TypeError(`tools.files.${kind} needs a path: tools.files.${kind}({ path: "..." })`); } \
            const clean = p.replace(/\\/+$/, ""); const cut = clean.lastIndexOf("/"); \
            const dir = cut < 0 ? "." : clean.slice(0, cut) || "/"; const name = cut < 0 ? clean : clean.slice(cut + 1); \
            let isDirectory = clean === "" || clean === "."; let isFile = false; \
            let cursor; while (!isDirectory && !isFile) { const r = await files.list(cursor === undefined ? { path: dir } : { path: dir, cursor }); \
            const e = r && !r.correction && Array.isArray(r.items) ? r.items.map(String) : []; \
            isDirectory = e.includes(name + "/"); isFile = e.includes(name); \
            if (!r || typeof r.nextCursor !== "string") { break; } cursor = r.nextCursor; } \
            const s = { path: p, exists: isFile || isDirectory, isFile, isDirectory }; \
            return kind === "stat" ? s : s[kind]; }); \
            for (const g of groups) { tools[g] = new Proxy(tools[g], { get(target, k) { \
            if (typeof k !== "string" || Reflect.has(target, k)) { return Reflect.get(target, k); } \
            const n = norm(k); const same = Object.keys(target).find((verb) => norm(verb) === n); if (same) { return target[same]; } \
            const inGroup = (paths) => (paths || []).filter((p) => p.startsWith(g + ".") && typeof target[p.slice(g.length + 1)] === "function"); \
            const path = inGroup(synonyms[n])[0] || inGroup(groupSynonyms[n])[0]; if (path) { return target[path.slice(g.length + 1)]; } \
            if (g === "files" && statNames[n] && typeof target.list === "function") { return statVerb(target, statNames[n]); } \
            if (shellVerbs.includes(n) && shellExecute()) { return g === "shell" && commandNames.includes(n) ? shellExecute() : refusedShell(g + "." + k); } \
            if (docNames.includes(n) && typeof globalThis.docs === "function") { return docsOf(g); } \
            const held = Object.keys(contained).filter((c) => n.includes(c) && inGroup(contained[c]).length > 0); \
            const longest = Math.max(0, ...held.map((c) => c.length)); \
            const meant = [...new Set(held.filter((c) => c.length === longest).flatMap((c) => inGroup(contained[c])))]; \
            if (meant.length === 1) { return onlyReading(g + "." + k, target[meant[0].slice(g.length + 1)]); } \
            const longForm = (verb) => { const v = norm(verb); const rest = n.slice(v.length); return n.startsWith(v) && rest.length > 0 && norm(g).startsWith(rest); }; \
            const ownHeld = Object.keys(target).filter((verb) => typeof target[verb] === "function" && norm(verb).length >= \(VerbSynonyms.containedVerbMinimumLength) && n.includes(norm(verb)) && !longForm(verb)); \
            const ownLongest = Math.max(0, ...ownHeld.map((verb) => norm(verb).length)); \
            const ownMeant = ownHeld.filter((verb) => norm(verb).length === ownLongest); \
            if (ownMeant.length === 1) { return onlyReading(g + "." + k, target[ownMeant[0]]); } \
            const other = groupNamed(n); if (other) { return readView(g + "." + k, base[other]); } \
            const files = g !== "files" && isGroup(base.files) ? base.files : undefined; \
            const heldReaders = Object.keys(contained).filter((c) => n.includes(c) && (contained[c] || []).some((p) => p.startsWith("files."))); \
            const longestReader = Math.max(0, ...heldReaders.map((c) => c.length)); \
            const meantReaders = [...new Set(heldReaders.filter((c) => c.length === longestReader).flatMap((c) => contained[c].filter((p) => p.startsWith("files."))))]; \
            const reader = files && readers.find((verb) => typeof files[verb] === "function" && (norm(verb) === n || (synonyms[n] || []).includes("files." + verb) || (ownHeld.length === 0 && !Object.keys(target).some(longForm) && meantReaders.length === 1 && meantReaders[0] === "files." + verb))); \
            if (reader) { return onlyReading(g + "." + k, files[reader]); } \
            return undefined; } }); } \
            const verbGroup = (name, f) => { if (typeof f !== "function") { return f; } \
            const proxy = new Proxy(f, { get(t, verb) { \
            if (typeof verb !== "string" || Reflect.has(t, verb)) { return Reflect.get(t, verb); } \
            const meant = globalThis.tools[verb]; return typeof meant === "function" ? onlyReading(`${name}.${verb}`, meant) : undefined; } }); \
            if (readFns.has(f)) { readFns.add(proxy); } if (refusals.has(f)) { refusals.add(proxy); } if (pathOfFn.has(f)) { pathOfFn.set(proxy, pathOfFn.get(f)); } \
            return proxy; }; \
            globalThis.tools = new Proxy(tools, { get(target, k) { \
            if (typeof k !== "string" || Reflect.has(target, k)) { return Reflect.get(target, k); } \
            const n = norm(k); \
            const top = Object.keys(target).find((name) => !isGroup(target[name]) && norm(name) === n); if (top) { return target[top]; } \
            const alias = groupAliases[n]; if (alias && isGroup(target[alias])) { return readView(k, target[alias]); } \
            const owners = groups.filter((g) => Object.keys(target[g]).some((verb) => norm(verb) === n)); \
            if (owners.length === 1) { return verbGroup(k, target[owners[0]][k]); } \
            if (owners.length > 1) { return verbGroup(k, () => { throw new TypeError(`tools.${k} is a verb of ${owners.join(" and ")}: call tools.${owners[0]}.${k}`); }); } \
            const path = (synonyms[n] || []).find((p) => { const [g, verb] = p.split("."); return isGroup(target[g]) && typeof target[g][verb] === "function"; }); \
            const sh = shellExecute(); \
            if (path) { const [g, verb] = path.split("."); return verbGroup(k, target[g][verb]); } \
            if (statNames[n] && isGroup(target.files) && typeof target.files.list === "function") { return statVerb(target.files, statNames[n]); } \
            if (docNames.includes(n) && typeof globalThis.docs === "function") { return globalThis.docs; } \
            if (shellVerbs.includes(n) && sh) { return verbGroup(k, commandNames.includes(n) ? sh : refusedShell(k)); } \
            if (!shellGroupNames.includes(n) || !sh) { return undefined; } \
            return new Proxy({}, { get(_, verb) { if (typeof verb !== "string") { return undefined; } const m = norm(verb); \
            if (shellVerbs.includes(m)) { return refusedShell(`${k}.${verb}`); } \
            if (docNames.includes(m) && typeof globalThis.docs === "function") { return globalThis.docs; } \
            return undefined; } }); } }); \
            })();
            """
    }
}
