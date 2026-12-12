// `GlobEngine` — the pattern validation, the bounded git-aware walk, and
// the newest-first order behind the `Glob` engine.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// GlobEngine.swift`, unchanged in behavior. One name changes: the sibling
// calls the success payload `GlobResult`, and this package gives that name
// to the verb's flat result (the Shell verbs name their flat results
// `<Verb>Result`), thus the engine's success payload is `GlobMatches`
// here. The sibling declares the types `public`; this package keeps them
// internal, the same way `FileWalker` and `PathGuard` beside them do.
//
// eventplan.md § "Consolidation of the siblings": the glob and grep verbs
// resolve, bound, and enumerate a search root through the shared
// `FileWalker`, and a corrective result stays in band, never thrown.

import Foundation
import FoundationModelsExtras

/// One page of the matches of one glob: the matching paths, newest first.
///
/// The ``files`` are paths relative to the session root, or absolute for a
/// file in another root of the session, sorted by modification time with the
/// most recently modified first. They are one page of the whole sorted list
/// (``ListPaging``); ``total`` counts each match of the whole list, and
/// ``nextCursor`` gives the next page while more matches follow. The walk
/// keeps only the matches of the page (``GlobPageHeap``), and the page is the
/// same as a cut of the whole sorted list. Two matches with the same time and
/// the same path each have their own place in that order, thus the pages of
/// the next cursors give each match one time.
struct GlobMatches: Encodable, Sendable {
    /// The glob pattern that produced these matches.
    let pattern: String

    /// The matching paths of the page, most recently modified first: relative
    /// to the session root, and absolute for a file in another root of the
    /// session.
    let files: [String]

    /// The number of matching files of the whole list, not of this page.
    let total: Int

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// Each denied path that held a file the pattern matches, one time and
    /// sorted (``FilesDeniedPaths``). The search skipped those files.
    var deniedPaths: [String] = []

    /// The cursor after each file of ``files``, in the same order, so a page
    /// that does not fit the room of the call can be cut to its first files
    /// and still give the cursor of the next call. Not a part of the answer.
    var cursors: [String] = []

    /// The keys of the answer: the cursors of the files are not one of them.
    private enum CodingKeys: String, CodingKey {
        case pattern, files, total, nextCursor, deniedPaths
    }
}

/// The outcome of one glob: either the matches or a corrective message.
///
/// The engine follows the upstream *return-don't-throw* convention (the same
/// convention ``PathViolation`` and ``ParseFailure`` embody): a page size
/// below 1 or a cursor of another search, an invalid glob, an unscoped broad pattern, a rejected search
/// root, or a missing directory is surfaced as a ``corrective(_:)`` message
/// the model reads and acts on within the same answer. The engine never
/// throws it. A thrown error ends the answer. Thus every recoverable
/// condition returns a value instead.
enum GlobOutput: CorrectiveEncodable, Sendable {
    /// A successful glob carrying the ``GlobMatches``.
    case content(GlobMatches)

    /// A recoverable failure carrying a corrective message for the model.
    case corrective(String)

    /// The successful ``GlobMatches`` (encoded inline), or `nil` for a corrective outcome.
    var successResult: GlobMatches? {
        if case .content(let matches) = self { return matches }
        return nil
    }

    /// The corrective message, or `nil` for a successful outcome.
    var correctiveMessage: String? {
        if case .corrective(let message) = self { return message }
        return nil
    }
}

/// Finds files whose relative path matches a glob pattern, newest first.
///
/// The engine validates the pattern (syntax, and — when the walk is
/// unscoped by a `path` — the broad-pattern guard), resolves and bounds the
/// search root through the context's ``PathGuard`` (refusing the filesystem
/// root), enumerates candidate files (via the libgit2 listing of the
/// repository when a repository is present and gitignore is respected, else
/// a plain `FileManager` walk),
/// matches each candidate against the pattern, and returns one page of the
/// whole list of the matches, sorted by modification time with the newest
/// first (see ``GlobMatches``).
///
/// **The cost of one page.** Each call walks the whole search root, but it
/// keeps only the best `first` + 1 matches past the cursor of the page, in a
/// ``GlobPageHeap``, and it counts each other match for the total. Thus the
/// matches that one page holds grow with the size of the page, not with the
/// size of the tree, and the engine sorts only the matches of the page. The
/// listing of the walk still holds the path of each candidate file (see
/// ``FileWalker``). Every recoverable failure is returned as
/// ``GlobOutput/corrective(_:)``; nothing here throws.
struct GlobEngine: Sendable {
    // MARK: Execution

    /// Finds the files matching `pattern` and returns them newest first, or a corrective message.
    ///
    /// Validates the pattern syntax and — when `path` is
    /// `nil` — the broad-pattern guard; resolves and bounds the search root
    /// through `context`'s ``PathGuard`` (refusing the filesystem root and a
    /// nonexistent directory); enumerates candidate files; matches each against
    /// the pattern (filename-only for a pattern with no `/` and no `**`, else the
    /// relative path); keeps the best matches past the cursor of `page`; and
    /// returns the page of the whole list, sorted by modification time with
    /// the newest first, that `page` asks for.
    ///
    /// - Parameters:
    ///   - pattern: the glob pattern to match.
    ///   - path: the directory to search, or `nil` to search the session root.
    ///   - caseSensitive: whether matching is case-sensitive; defaults to `false`.
    ///   - respectGitIgnore: whether a present repository's ignore rules are
    ///     honored (via the libgit2 listing); defaults to `true`. `false` does not
    ///     turn off the host exclude patterns of `context`: the model sets
    ///     this argument, but the host patterns are the rule of the host,
    ///     and the model must not turn them off.
    ///   - page: the size of the page and the cursor of the page before;
    ///     the default is the first page of ``ListPaging/defaultSize`` files.
    ///   - context: the shared session context supplying the path guard,
    ///     the root, and the host exclude patterns.
    /// - Returns: the ``GlobOutput/content(_:)`` page on success, or a
    ///   ``GlobOutput/corrective(_:)`` message the model can act on.
    func run(
        pattern: String,
        path: String? = nil,
        caseSensitive: Bool = false,
        respectGitIgnore: Bool = true,
        page: PageArguments = PageArguments(),
        in context: FileContext
    ) async -> GlobOutput {
        let list = Self.pageList(
            pattern: pattern, path: path, caseSensitive: caseSensitive, respectGitIgnore: respectGitIgnore)
        return await Self.prepare(pattern: pattern, path: path, page: page, list: list, in: context)
            .resolveAsync(corrective: GlobOutput.corrective) { prepared in
                var deniedPaths: [String] = []
                let output = await Self.page(pattern: pattern, request: prepared.request, list: list) { heap in
                    deniedPaths = await Self.collectMatches(
                        into: &heap,
                        compiled: prepared.compiled,
                        caseSensitive: caseSensitive,
                        respectGitIgnore: respectGitIgnore,
                        excludePatterns: context.excludePatterns,
                        deniedPaths: context.pathGuard.resolvedDeniedPaths(),
                        walkRoot: prepared.walkRoot,
                        sessionRoot: FileWalker.canonicalDirectory(context.root),
                        roots: context.pathGuard.allWorkspaceRoots
                    )
                }
                guard case .content(var matches) = output else { return output }
                matches.deniedPaths = deniedPaths.sorted()
                return .content(matches)
            }
    }

    /// Gives one page of the matches that a listing offers.
    ///
    /// The listing offers each match to a ``GlobPageHeap``, which keeps only
    /// the best matches past the cursor of the page. The walk of
    /// ``run(pattern:path:caseSensitive:respectGitIgnore:page:in:)`` is the
    /// listing of a search; a test can give a fake listing.
    ///
    /// - Parameters:
    ///   - pattern: the glob pattern of the search.
    ///   - request: the size of the page and the cursor of the page before.
    ///   - list: the identity of the list, which the cursor must name.
    ///   - listing: offers each match to the heap that it gets.
    /// - Returns: the page, or the correction of a cursor that does not fit the list.
    static func page(
        pattern: String, request: PageRequest, list: PageList, listing: (inout GlobPageHeap) async -> Void
    ) async -> GlobOutput {
        var heap = GlobPageHeap(request: request)
        await listing(&heap)
        return cut(heap, pattern: pattern, list: list)
    }

    // MARK: Pages

    /// The name of the list of a glob, in the identity of its cursors.
    private static let pageListName = "glob"

    /// The identity of the list of one glob: each argument that changes the
    /// set or the order of its matches. A cursor of another list gives
    /// ``PageError/invalidCursor``.
    ///
    /// - Parameters:
    ///   - pattern: the glob pattern.
    ///   - path: the requested search directory, or `nil` for the session root.
    ///   - caseSensitive: whether matching is case-sensitive.
    ///   - respectGitIgnore: whether a present repository's ignore rules are honored.
    /// - Returns: the identity of the list.
    static func pageList(
        pattern: String, path: String?, caseSensitive: Bool, respectGitIgnore: Bool
    ) -> PageList {
        PageList(
            pageListName,
            parts: [
                FilesToolAnswer.listPart(pattern), FilesToolAnswer.listPart(path),
                FilesToolAnswer.listPart(caseSensitive), FilesToolAnswer.listPart(respectGitIgnore),
            ])
    }

    /// Checks the page of one glob, before the walk: the size and the cursor.
    ///
    /// A caller that gives the shared page codes (an endpoint) calls it before
    /// the search, thus the error keeps its type; ``run(pattern:path:caseSensitive:respectGitIgnore:page:in:)``
    /// calls it too and gives the error as a correction.
    ///
    /// - Parameters:
    ///   - page: the size of the page and the cursor of the page before.
    ///   - list: the identity of the list, which the cursor must name.
    /// - Returns: the request of the page.
    /// - Throws: ``PageError/pageSizeBelowOne`` for a size below 1, and
    ///   ``PageError/invalidCursor`` for a text that is not a cursor or a
    ///   cursor of another list.
    static func pageRequest(_ page: PageArguments, in list: PageList) throws(PageError) -> PageRequest {
        let request = try page.request()
        _ = try request.after(in: list)
        return request
    }

    /// Cuts the page from the matches that the walk kept.
    ///
    /// - Parameters:
    ///   - heap: the best matches past the cursor, and the count of each match.
    ///   - pattern: the glob pattern of the search.
    ///   - list: the identity of the list.
    /// - Returns: the page, or the correction of a cursor that does not fit the list.
    private static func cut(_ heap: GlobPageHeap, pattern: String, list: PageList) -> GlobOutput {
        do throws(PageError) {
            return .content(try heap.matches(pattern: pattern, list: list))
        } catch {
            return .corrective(pageErrorMessage(error))
        }
    }

    // MARK: Input validation

    /// A pre-search rejection, carrying the corrective message to hand back.
    ///
    /// Every pre-search check produces the same thing — one corrective string —
    /// so they share one error type, ``CorrectiveRejection``. It conforms to
    /// ``CorrectiveFailure``, which is what lets
    /// ``run(pattern:path:caseSensitive:respectGitIgnore:page:in:)`` unwrap them
    /// through the shared ``Swift/Result/resolveAsync(corrective:then:)`` rather
    /// than its own `switch`. ``PathViolation`` is deliberately not reused:
    /// only one of these rejections is about a path.
    private typealias Rejection = CorrectiveRejection

    /// The validated inputs of one search: the compiled pattern, where to
    /// walk, and the page to cut.
    private struct PreparedSearch {
        /// The compiled glob pattern to match candidates against.
        let compiled: GlobPattern

        /// The canonical directory the walk starts from.
        let walkRoot: URL

        /// The size of the page and the cursor of the page before.
        let request: PageRequest
    }

    /// Validates and compiles the pattern and resolves the search root, or rejects.
    ///
    /// Holds *all* of the pre-search branching — the page request, the
    /// broad-pattern guard, glob compilation, and search-root resolution — so
    /// the caller is left with a single success/failure fork ahead of the walk
    /// rather than four checks interleaved with it. A bad page fails here,
    /// before the walk, thus it costs no walk.
    ///
    /// Checks run in that order and stop at the first failure, because a
    /// corrective is one message: reporting a broad pattern *and* a bad search
    /// root would be one message the model cannot act on cleanly.
    ///
    /// - Parameters:
    ///   - pattern: the raw glob pattern.
    ///   - path: the requested search directory, or `nil` for the session root.
    ///   - page: the size of the page and the cursor of the page before.
    ///   - list: the identity of the list, which the cursor must name.
    ///   - context: the shared session context supplying the path guard and root.
    /// - Returns: `.success` with the ``PreparedSearch``, or `.failure` with the
    ///   first ``Rejection``.
    private static func prepare(
        pattern: String,
        path: String?,
        page: PageArguments,
        list: PageList,
        in context: FileContext
    ) -> Result<PreparedSearch, Rejection> {
        let request: PageRequest
        do throws(PageError) {
            request = try pageRequest(page, in: list)
        } catch {
            return .failure(Rejection(correctiveMessage: pageErrorMessage(error)))
        }
        guard path != nil || !isBroad(pattern) else {
            return .failure(Rejection(correctiveMessage: broadPatternMessage(pattern)))
        }
        guard let compiled = try? GlobPattern(pattern) else {
            return .failure(Rejection(correctiveMessage: invalidPatternMessage(pattern)))
        }
        return resolveSearchRoot(path: path, in: context)
            .mapError { Rejection(correctiveMessage: $0.correctiveMessage) }
            .map { PreparedSearch(compiled: compiled, walkRoot: $0, request: request) }
    }

    // MARK: Search-root resolution

    /// Resolves and bounds the search root, returning the canonical directory URL or a corrective message.
    ///
    /// A given `path` is validated through the context's ``PathGuard`` (which
    /// enforces the workspace boundary); an absent `path` searches the session
    /// root directly. The resolved root is then refused if it is the filesystem
    /// root and rejected if it does not name an existing directory.
    ///
    /// - Parameters:
    ///   - path: the requested search directory, or `nil` for the session root.
    ///   - context: the shared session context supplying the path guard and root.
    /// - Returns: `.success` with the canonical search-root URL, or `.failure`
    ///   with a corrective ``PathViolation``.
    private static func resolveSearchRoot(path: String?, in context: FileContext) -> Result<URL, PathViolation> {
        FileWalker.resolveRequestedPath(path, in: context) { context.pathGuard.validate($0, for: .directory) }
            .flatMap { resolved in FileWalker.boundDirectory(resolved, in: context) }
            .flatMap { canonical in
                FileWalker.isDirectory(canonical.path)
                    ? .success(canonical)
                    : .failure(PathViolation(
                            directoryMissingMessage(context.pathGuard.shownPath(path ?? canonical.path))))
            }
    }

    // MARK: Matching

    /// A matching file: its path in the result and its modification time.
    struct Match: Sendable {
        /// The matching file's path in the result, in the form of ``GlobMatches/files``.
        let resultPath: String

        /// The matching file's modification time in milliseconds since 1970,
        /// the order value of its page cursor.
        let modificationMilliseconds: Int64

        /// The place of the match in the order of the page: a match of a
        /// greater rank comes first: the newest modification first, and for
        /// one modification time, the path in descending order. Two matches
        /// of one rank are copies (``GlobPageHeap``).
        var rank: (Int64, String) {
            (modificationMilliseconds, resultPath)
        }
    }

    /// The number of milliseconds in one second.
    private static let millisecondsPerSecond = 1000.0

    /// Offers each file under `walkRoot` matching the compiled pattern to the
    /// page.
    ///
    /// Enumerates candidate files, matches each against the pattern relative to
    /// `walkRoot` (filename-only or full relative path per the pattern's shape),
    /// and offers the path of each match in the result, paired with its
    /// modification time, to `heap`. The heap counts each match and keeps
    /// only the best matches past the cursor of the page, thus the walk holds
    /// no list of the matches.
    ///
    /// - Parameters:
    ///   - heap: the page that counts each match and keeps the best ones.
    ///   - compiled: the compiled glob pattern.
    ///   - caseSensitive: whether matching is case-sensitive.
    ///   - respectGitIgnore: whether a present repository's ignore rules are honored.
    ///   - excludePatterns: the host exclude patterns, which apply whatever
    ///     `respectGitIgnore` says.
    ///   - deniedPaths: the denied paths of the session: the walk skips each
    ///     file in one of them.
    ///   - walkRoot: the canonical search root.
    ///   - sessionRoot: the canonical session root. The path of a file in it is
    ///     relative to it, and the path of each other file is absolute.
    ///   - roots: the roots of the session (see
    ///     ``FileWalker/walkAndVisit(walkRoot:sessionRoot:roots:respectGitIgnore:excludePatterns:deniedPaths:accept:visit:)``).
    /// - Returns: each denied path that held a matching file, one time.
    private static func collectMatches(
        into heap: inout GlobPageHeap,
        compiled: GlobPattern,
        caseSensitive: Bool,
        respectGitIgnore: Bool,
        excludePatterns: ExcludePatterns,
        deniedPaths: FilesDeniedPaths.Resolved,
        walkRoot: URL,
        sessionRoot: URL,
        roots: [URL]
    ) async -> [String] {
        await FileWalker.walkAndVisit(
            walkRoot: walkRoot,
            sessionRoot: sessionRoot,
            roots: roots,
            respectGitIgnore: respectGitIgnore,
            excludePatterns: excludePatterns,
            deniedPaths: deniedPaths,
            accept: { _, relativeToWalk in
                compiled.matches(relativePath: relativeToWalk, caseSensitive: caseSensitive)
            },
            visit: { absolute, shownPath in
                guard let date = modificationDate(ofAbsolute: absolute) else { return }
                let milliseconds = (date.timeIntervalSince1970 * millisecondsPerSecond).rounded(.down)
                heap.offer(Match(resultPath: shownPath, modificationMilliseconds: Int64(milliseconds)))
            }
        )
    }

    // MARK: Filesystem probes

    /// The modification date of a file, or `nil` when it cannot be read.
    ///
    /// - Parameter path: the absolute path of the file.
    /// - Returns: the modification date, or `nil` when the file is missing or
    ///   its attributes cannot be read.
    private static func modificationDate(ofAbsolute path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    // MARK: Broad-pattern guard

    /// The literal prefix of the broad `**/*.ext` bare-extension pattern shape.
    private static let broadExtensionPrefix = "**/*."

    /// The glob metacharacters that, if present in a bare extension, disqualify the broad shape.
    private static let globMetacharacters: Set<Character> = ["*", "?", "[", "]", "/"]

    /// A broad-pattern rule: either an exact literal or the `**/*.ext` bare-extension shape.
    ///
    /// The broad set is expressed as data — a table of these rules interpreted by
    /// the single ``isBroad(_:)`` code path — rather than parallel branches, so a
    /// new broad shape is one table entry, not another `if`.
    private enum BroadPatternRule {
        /// A pattern equal to a fixed literal (for example `*` or `**/*`).
        case exact(String)

        /// A pattern of the `**/*.ext` shape: a bare, wildcard-free extension.
        case bareExtension

        /// Whether `pattern` is broad under this rule.
        ///
        /// - Parameter pattern: the pattern to test.
        /// - Returns: `true` when `pattern` is broad under this rule.
        func matches(_ pattern: String) -> Bool {
            switch self {
            case .exact(let literal):
                return pattern == literal
            case .bareExtension:
                return GlobEngine.isBareExtensionGlob(pattern)
            }
        }
    }

    /// The broad patterns rejected when the walk is unscoped by a `path`.
    ///
    /// The literals plus the bare-extension shape are the set refused without a
    /// scoping `path`. A bare `**` is included alongside `**/*` because it too
    /// matches every file under the walk root (``GlobPattern`` reduces a lone
    /// recursive component to "match anything"), so leaving it out would let the
    /// broadest possible pattern slip past a guard whose whole purpose is to
    /// prevent whole-session walks.
    private static let broadPatternRules: [BroadPatternRule] = [
        .exact("*"),
        .exact(GlobPattern.recursiveComponent),
        .exact("**/*"),
        .exact("*.*"),
        .bareExtension,
    ]

    /// Whether a pattern is too broad to search an unscoped session root.
    ///
    /// - Parameter pattern: the raw pattern to test.
    /// - Returns: `true` when any ``broadPatternRules`` entry matches.
    private static func isBroad(_ pattern: String) -> Bool {
        broadPatternRules.contains { $0.matches(pattern) }
    }

    /// Whether a pattern is the broad `**/*.ext` shape: `**/*.` then a bare, wildcard-free extension.
    ///
    /// - Parameter pattern: the raw pattern to test.
    /// - Returns: `true` when `pattern` is `**/*.` followed by a non-empty run of
    ///   characters containing no glob metacharacter.
    private static func isBareExtensionGlob(_ pattern: String) -> Bool {
        guard pattern.hasPrefix(broadExtensionPrefix) else { return false }
        let ext = pattern.dropFirst(broadExtensionPrefix.count)
        guard !ext.isEmpty else { return false }
        return !ext.contains(where: globMetacharacters.contains)
    }

    // MARK: Corrective messages

    /// The corrective message of a page that cannot be cut: the shared code
    /// of the error, then its text, as each page of a tool gives it.
    ///
    /// - Parameter error: the page error.
    /// - Returns: the corrective message.
    private static func pageErrorMessage(_ error: PageError) -> String {
        "\(error.code): \(error.message)"
    }

    /// A corrective message telling the caller to scope a broad pattern with a `path`.
    ///
    /// - Parameter pattern: the rejected broad pattern.
    /// - Returns: the corrective message.
    private static func broadPatternMessage(_ pattern: String) -> String {
        "The pattern `\(pattern)` is too broad to search the whole session; provide a `path` to scope the search."
    }

    /// A corrective message for a pattern that is not valid glob syntax.
    ///
    /// - Parameter pattern: the rejected pattern.
    /// - Returns: the corrective message.
    private static func invalidPatternMessage(_ pattern: String) -> String {
        "The `pattern` is not a valid glob pattern: \(pattern)"
    }

    /// A corrective message for a search directory that does not exist.
    ///
    /// - Parameter path: the requested search directory.
    /// - Returns: the corrective message.
    private static func directoryMissingMessage(_ path: String) -> String {
        "The search directory does not exist: \(path)"
    }
}

/// A rejected glob pattern, thrown while compiling invalid syntax.
///
/// The only recoverable condition inside the engine that is expressed as a
/// thrown error rather than a returned value: it is absorbed at the single
/// ``GlobPattern`` construction site in ``GlobEngine`` — the `try?` in
/// ``GlobEngine/prepare(pattern:path:in:)`` — and turned into a corrective
/// message there, keeping the engine's public surface faithful to the
/// *return-don't-throw* convention.
struct GlobPatternError: Error {}

/// A compiled glob pattern that matches a relative path or a filename.
///
/// A direct port of the Rust `glob` crate's semantics the `files` tool relies
/// on: `*` matches any run of characters within one path component, `?` matches
/// one such character, `[...]` matches a character class (with `!` or `^`
/// negation and `a-z` ranges), and a `**` component matches any number of path
/// components including zero. A pattern with no `/` and no `**` is
/// ``isFilenameOnly`` and matches against the candidate's filename alone; any
/// other pattern matches against the whole path relative to the search root.
struct GlobPattern {
    /// The `**` glob component that matches any number of path components, including zero.
    static let recursiveComponent = "**"

    /// One path-separated component of a compiled pattern.
    ///
    /// The `Segment` is the compiled form of one component: the tokens of
    /// main, or the tokens of the caseless match of the host patterns.
    enum Component<Segment: Sendable>: Sendable {
        /// A `**` component, matching any number of path components including zero.
        case recursive

        /// A single-component pattern, matching exactly one path component.
        case segment(Segment)
    }

    /// One token within a single-component pattern.
    private enum Token: Sendable {
        /// The `*` wildcard, matching any run of characters within the component.
        case anyRun

        /// The `?` wildcard, matching exactly one character within the component.
        case singleCharacter

        /// A literal character, matched with the requested case sensitivity.
        case literal(Character)

        /// A `[...]` character class.
        case characterClass(CharacterClass)
    }

    /// A parsed `[...]` character class: its members, ranges, and negation.
    struct CharacterClass: Sendable {
        /// Whether the class is negated (`[!...]` or `[^...]`).
        let negated: Bool

        /// The individual member characters.
        let characters: [Character]

        /// The inclusive character ranges, each a `(low, high)` pair.
        let ranges: [(Character, Character)]

        /// Whether a character is a member of this class, under the requested case sensitivity.
        ///
        /// - Parameters:
        ///   - character: the character to test.
        ///   - caseSensitive: whether membership is case-sensitive.
        /// - Returns: `true` when `character` is in the class (accounting for negation).
        func contains(_ character: Character, caseSensitive: Bool) -> Bool {
            var hit = characters.contains { GlobPattern.charactersEqual($0, character, caseSensitive: caseSensitive) }
            if !hit {
                hit = ranges.contains {
                    GlobPattern.character(character, inRange: $0.0, through: $0.1, caseSensitive: caseSensitive)
                }
            }
            return negated ? !hit : hit
        }
    }

    /// The compiled path components of the pattern.
    private let components: [Component<[Token]>]

    /// The compiled path components for the caseless match of the host
    /// patterns (see ``CaselessPath``). They split the pattern at each `/`
    /// scalar, and a `*`, `?` or `[` scalar is syntax also when a mark follows it.
    /// `nil` when they do not compile and the components of main do (a `[`
    /// that a mark follows is a literal for main): then only the comparison
    /// of main matches, and the pattern is not less strict than main.
    let caselessComponents: [Component<[CaselessToken]>]?

    /// Whether the pattern targets the filename alone (no `/`, no `**`, and
    /// not compiled to match the whole path).
    let isFilenameOnly: Bool

    /// Compiles a raw glob pattern.
    ///
    /// - Parameters:
    ///   - pattern: the raw glob pattern.
    ///   - matchesWholePath: whether the pattern always matches the whole
    ///     relative path. The default, `false`, makes a pattern with no `/`
    ///     and no `**` match the filename alone. The host exclude patterns
    ///     pass `true`, because an anchored gitignore pattern such as `/out.txt`
    ///     matches `out.txt` at the root and not `sub/out.txt`.
    /// - Throws: ``GlobPatternError`` when the pattern contains invalid syntax
    ///   (currently an unterminated `[` character class).
    init(_ pattern: String, matchesWholePath: Bool = false) throws {
        isFilenameOnly =
            !matchesWholePath && !pattern.contains("/") && !pattern.contains(Self.recursiveComponent)
        var compiled: [Component<[Token]>] = []
        for part in pattern.split(separator: "/", omittingEmptySubsequences: false) {
            if String(part) == Self.recursiveComponent {
                compiled.append(.recursive)
            } else {
                compiled.append(.segment(try Self.compileSegment(part)))
            }
        }
        components = compiled.isEmpty ? [.segment([])] : compiled
        caselessComponents = try? Self.compileCaseless(pattern)
    }

    /// Whether a relative path matches this pattern under the requested case sensitivity.
    ///
    /// A ``isFilenameOnly`` pattern matches against the path's last component; any
    /// other pattern matches against the whole path split into components.
    ///
    /// - Parameters:
    ///   - relativePath: the candidate path relative to the search root.
    ///   - caseSensitive: whether matching is case-sensitive.
    /// - Returns: `true` when the path matches.
    func matches(relativePath: String, caseSensitive: Bool) -> Bool {
        var steps = 0
        return matches(relativePath: relativePath, caseSensitive: caseSensitive, steps: &steps)
    }

    /// Whether a relative path matches this pattern, and the number of steps of the match.
    ///
    /// The test seam of ``matches(relativePath:caseSensitive:)``. A step is one
    /// compare of a pattern position with a name position, or one `**` state
    /// that a path component carries. The steps are not more than the pattern
    /// length plus one, times the path length plus one.
    ///
    /// - Parameters:
    ///   - relativePath: the candidate path relative to the search root.
    ///   - caseSensitive: whether matching is case-sensitive.
    ///   - steps: the counter that each step of the match increments.
    /// - Returns: `true` when the path matches.
    func matches(relativePath: String, caseSensitive: Bool, steps: inout Int) -> Bool {
        let pathComponents = relativePath.split(separator: "/", omittingEmptySubsequences: true)
        if isFilenameOnly {
            guard case .segment(let tokens) = components[0], let filename = pathComponents.last else { return false }
            return Self.segmentMatches(tokens, Array(filename), caseSensitive: caseSensitive, steps: &steps)
        }
        // The lazy map makes the characters of each component one time.
        return Self.componentsMatch(components, pathComponents.lazy.map { [Character]($0) }, steps: &steps) {
            tokens, characters, steps in
            Self.segmentMatches(tokens, characters, caseSensitive: caseSensitive, steps: &steps)
        }
    }

    // MARK: Component matching

    /// Whether the pattern components match the path components, with `**` as any number of components.
    ///
    /// The match keeps a set of states. A state is the index of the next
    /// pattern component. For each path component, a `**` state stays, and a
    /// segment state goes to the next index when its segment matches the
    /// component. Each state is in the set one time only, thus the match does
    /// not backtrack: each pattern component meets each path component one
    /// time at most.
    ///
    /// - Parameters:
    ///   - patternComponents: the compiled pattern components.
    ///   - pathComponents: the path components.
    ///   - steps: the counter that each step of the match increments.
    ///   - segmentMatches: whether one compiled segment matches one path
    ///     component; it increments the steps of its own match.
    /// - Returns: `true` when the components match.
    static func componentsMatch<Segment: Sendable, Name>(
        _ patternComponents: [Component<Segment>],
        _ pathComponents: some Sequence<Name>,
        steps: inout Int,
        segmentMatches: (Segment, Name, inout Int) -> Bool
    ) -> Bool {
        var states = recursiveClosure(of: [0], in: patternComponents)
        for pathComponent in pathComponents {
            var nextStates: [Int] = []
            for state in states where state < patternComponents.count {
                switch patternComponents[state] {
                case .recursive:
                    steps += 1
                    nextStates.append(state)
                case .segment(let segment):
                    if segmentMatches(segment, pathComponent, &steps) {
                        nextStates.append(state + 1)
                    }
                }
            }
            states = recursiveClosure(of: nextStates, in: patternComponents)
            if states.isEmpty { return false }
        }
        return states.contains(patternComponents.count)
    }

    /// The set of states, with each state that a `**` can skip, in increasing order.
    ///
    /// A `**` matches zero path components too, thus a state at a `**` also
    /// gives the state after it.
    ///
    /// - Parameters:
    ///   - states: the states before the closure.
    ///   - patternComponents: the compiled pattern components.
    /// - Returns: each state of `states` and each state after a `**` run from one of them, one time each.
    private static func recursiveClosure<Segment: Sendable>(
        of states: [Int], in patternComponents: [Component<Segment>]
    ) -> [Int] {
        var isMember = [Bool](repeating: false, count: patternComponents.count + 1)
        for state in states {
            var next = state
            while !isMember[next] {
                isMember[next] = true
                guard next < patternComponents.count, case .recursive = patternComponents[next] else { break }
                next += 1
            }
        }
        return isMember.indices.filter { isMember[$0] }
    }

    /// Whether a single-component token sequence matches a component's characters.
    ///
    /// The match uses two positions and the position of the last `*`. A `?`,
    /// a literal, and a character class each consume one character. When a
    /// token does not match, the last `*` takes one more character and the
    /// match continues after that `*`. An earlier `*` never takes more
    /// characters: the last `*` can take each run that the earlier one can.
    /// Thus the steps are not more than the token count plus one, times the
    /// character count plus one.
    ///
    /// - Parameters:
    ///   - tokens: the compiled tokens of one pattern component.
    ///   - characters: the candidate component's characters.
    ///   - caseSensitive: whether matching is case-sensitive.
    ///   - steps: the counter that each step of the match increments.
    /// - Returns: `true` when the tokens match the characters exactly.
    private static func segmentMatches(
        _ tokens: [Token],
        _ characters: [Character],
        caseSensitive: Bool,
        steps: inout Int
    ) -> Bool {
        var tokenIndex = 0
        var characterIndex = 0
        var lastAnyRun: (tokenIndex: Int, characterIndex: Int)?
        while characterIndex < characters.count {
            steps += 1
            if tokenIndex < tokens.count, case .anyRun = tokens[tokenIndex] {
                lastAnyRun = (tokenIndex, characterIndex)
                tokenIndex += 1
            } else if tokenIndex < tokens.count,
                token(tokens[tokenIndex], matches: characters[characterIndex], caseSensitive: caseSensitive)
            {
                tokenIndex += 1
                characterIndex += 1
            } else if let anyRun = lastAnyRun {
                lastAnyRun = (anyRun.tokenIndex, anyRun.characterIndex + 1)
                tokenIndex = anyRun.tokenIndex + 1
                characterIndex = anyRun.characterIndex + 1
            } else {
                return false
            }
        }
        while tokenIndex < tokens.count, case .anyRun = tokens[tokenIndex] {
            tokenIndex += 1
        }
        return tokenIndex == tokens.count
    }

    /// Whether one token that consumes one character matches a character.
    ///
    /// - Parameters:
    ///   - token: a `?`, a literal, or a character class token.
    ///   - character: the candidate character.
    ///   - caseSensitive: whether matching is case-sensitive.
    /// - Returns: `true` when the token matches the character; `false` for a `*` run.
    private static func token(_ token: Token, matches character: Character, caseSensitive: Bool) -> Bool {
        switch token {
        case .anyRun:
            return false
        case .singleCharacter:
            return true
        case .literal(let expected):
            return charactersEqual(expected, character, caseSensitive: caseSensitive)
        case .characterClass(let characterClass):
            return characterClass.contains(character, caseSensitive: caseSensitive)
        }
    }

    // MARK: Compilation

    /// Compiles one path component into a token sequence.
    ///
    /// Collapses consecutive `*` into a single ``Token/anyRun``, because a run of
    /// `*` matches the same characters as one `*`.
    ///
    /// - Parameter part: the raw component text.
    /// - Returns: the compiled tokens.
    /// - Throws: ``GlobPatternError`` when a `[` character class is unterminated.
    private static func compileSegment(_ part: Substring) throws -> [Token] {
        let characters = Array(part)
        var tokens: [Token] = []
        var index = 0
        while index < characters.count {
            switch characters[index] {
            case "*":
                if case .anyRun = tokens.last {} else { tokens.append(.anyRun) }
                index += 1
            case "?":
                tokens.append(.singleCharacter)
                index += 1
            case "[":
                let (characterClass, nextIndex) = try parseCharacterClass(characters, from: index)
                tokens.append(.characterClass(characterClass))
                index = nextIndex
            default:
                tokens.append(.literal(characters[index]))
                index += 1
            }
        }
        return tokens
    }

    /// Parses a `[...]` character class starting at the opening bracket.
    ///
    /// Honors a leading `!` or `^` negation, treats a `]` immediately after the
    /// opening (or negation) as a literal member, and reads `a-z` ranges.
    ///
    /// - Parameters:
    ///   - characters: the component's characters.
    ///   - start: the index of the opening `[`.
    /// - Returns: the parsed class and the index just past the closing `]`.
    /// - Throws: ``GlobPatternError`` when no closing `]` is found.
    private static func parseCharacterClass(
        _ characters: [Character],
        from start: Int
    ) throws -> (CharacterClass, Int) {
        let parts = try parseClassParts(characters, from: start)
        return (CharacterClass(negated: parts.negated, characters: parts.members, ranges: parts.ranges), parts.next)
    }

    /// Parses the parts of a `[...]` character class starting at the opening
    /// bracket. The elements are characters for main, and scalars for the
    /// caseless match of the host patterns.
    ///
    /// Honors a leading `!` or `^` negation, treats a `]` immediately after the
    /// opening (or negation) as a literal member, and reads `a-z` ranges.
    ///
    /// - Parameters:
    ///   - elements: the component's characters or scalars.
    ///   - start: the index of the opening `[`.
    /// - Returns: the negation, the members, the ranges, and the index just
    ///   past the closing `]`.
    /// - Throws: ``GlobPatternError`` when no closing `]` is found.
    static func parseClassParts<Element: Equatable & ExpressibleByUnicodeScalarLiteral>(
        _ elements: [Element],
        from start: Int
    ) throws -> (negated: Bool, members: [Element], ranges: [(Element, Element)], next: Int) {
        var index = start + 1
        var negated = false
        if index < elements.count, elements[index] == "!" || elements[index] == "^" {
            negated = true
            index += 1
        }

        var members: [Element] = []
        var ranges: [(Element, Element)] = []
        if index < elements.count, elements[index] == "]" {
            members.append("]")
            index += 1
        }

        while index < elements.count, elements[index] != "]" {
            let dashIndex = index + 1
            let highIndex = dashIndex + 1
            if highIndex < elements.count, elements[dashIndex] == "-", elements[highIndex] != "]" {
                ranges.append((elements[index], elements[highIndex]))
                index = highIndex + 1
            } else {
                members.append(elements[index])
                index += 1
            }
        }

        guard index < elements.count, elements[index] == "]" else { throw GlobPatternError() }
        return (negated, members, ranges, index + 1)
    }

    // MARK: Case-aware comparison

    /// Whether two characters are equal under the requested case sensitivity.
    ///
    /// - Parameters:
    ///   - lhs: the first character.
    ///   - rhs: the second character.
    ///   - caseSensitive: whether the comparison is case-sensitive.
    /// - Returns: `true` when the characters are equal (case-folded when insensitive).
    private static func charactersEqual(_ lhs: Character, _ rhs: Character, caseSensitive: Bool) -> Bool {
        caseSensitive ? lhs == rhs : lhs.lowercased() == rhs.lowercased()
    }

    /// Whether a character falls within an inclusive range under the requested case sensitivity.
    ///
    /// Compares by the first Unicode scalar; when case-insensitive, both the
    /// lowercase and uppercase forms of the character are tried against the range.
    /// A form can have more than one character (the upper case of ß is SS), thus
    /// the comparison takes the first scalar of the text, and makes no
    /// `Character` of it.
    ///
    /// - Parameters:
    ///   - character: the character to test.
    ///   - low: the inclusive low bound.
    ///   - high: the inclusive high bound.
    ///   - caseSensitive: whether the comparison is case-sensitive.
    /// - Returns: `true` when the character is within the range.
    private static func character(
        _ character: Character,
        inRange low: Character,
        through high: Character,
        caseSensitive: Bool
    ) -> Bool {
        func scalarInRange(_ candidate: String) -> Bool {
            guard
                let value = candidate.unicodeScalars.first?.value,
                let lowValue = low.unicodeScalars.first?.value,
                let highValue = high.unicodeScalars.first?.value
            else {
                return false
            }
            return value >= lowValue && value <= highValue
        }
        if scalarInRange(String(character)) { return true }
        guard !caseSensitive else { return false }
        return scalarInRange(character.lowercased()) || scalarInRange(character.uppercased())
    }
}
