import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Logging
import Operations

/// Builds the did-you-mean repair hint appended to a `runCode` error when a
/// snippet called a `tools.*` path that does not exist.
///
/// The wrong-guess moment is the highest-leverage point in the whole
/// search-then-call interaction: a model that invents `tools.getItinerary`
/// and receives only JavaScriptCore's bare `TypeError` routinely gives up —
/// narrating a plan or fabricating an answer instead of repairing. This
/// type turns that dead end into a ramp: it extracts the failed path from
/// the exception message, searches the catalog's real entries for it, and
/// renders the closest ones in the same signature-plus-example block
/// format `searchTools` results use — so the repair material is already in the
/// exact shape the model knows how to call.
///
/// **One search of the catalog answers a guess.** It is the search of the
/// metadata registry (`MetadataSearcher`) with all its signals, and this type
/// has no ranker, no weight and no threshold of its own. The trigram signal
/// reads the path, the name and the other names of each entry, so it settles a
/// guess that is almost a real name: `getWeatherForecast` for `getWeather`,
/// `files.raed` for `files.read`. The word signal and the embedder read what
/// an entry is *for*, so they settle a guess that is a synonym:
/// `getItinerary` for `getTrip`, whose description says "in itinerary order".
///
/// The search is retrieval-only: no selection tier, so repairing a wrong guess
/// costs no generation. It ranks with the bundle's embedder when the host gave
/// one, one query embed per hint. The first hint does not wait for the
/// embeddings of the catalog, and ranks with the keyword signals.
///
/// How many entries the hint names depends on the group of the guess — see
/// ``nearPathLimit`` and ``synonymLimit``.
///
/// One failure stands before the search. A model that knows an operation
/// tool by its fused form calls the group object itself —
/// `tools.notes({ op: "tag note", ... })` — and JavaScriptCore answers that
/// `tools.notes` is not a function. The path is real: it is the group the
/// registry mounts the verbs under, and the hint must not say that it does not
/// exist. So `hint(...)` reads the group off the surface first and lists its
/// verbs as `tools.<group>.<verb>`, the first ``groupVerbLimit`` at most — see
/// ``groupCallResolution(forGroup:in:hasDiscovery:)``.
///
/// A second failure also stands before the search: a name that
/// ``VerbSynonyms`` knows, such as `tools.files.find`. It is a lookup and not
/// a ranking — see ``verbAliasResolution(for:in:hasDiscovery:)``. The
/// other names are also metadata of their entries, so the search finds them,
/// but the search alone does not give the same hints. Measured on 2026-12-07
/// with registry ad82d0a over the files, shell, git and environment verbs
/// with no embedder: the search names nothing for `files.rmdir` and
/// `files.erase`, `files.removeDirectory` for `files.Remove`, and
/// `git.changes` first for `files.deleteFiles`. A name that is not the query
/// word, a prefix of it or one edit from it is not found by the trigram
/// signal.
///
/// Since SWE-bench run bench24-1023b the `tools.*` preamble also binds most
/// rows as callable aliases ("Postel's rule"), thus a hint answers only a row
/// that is not bound — a rollback — a made-up verb that holds a real one
/// (`files.deleteFiles`), or a host whose snippet reached a name another way.
///
/// Alongside the suggestions, a resolution carries a ``RepairDirective`` —
/// what the error's closing line should tell the model to do next. It is
/// always ``RepairDirective/repairSnippet``: the text of each tier already
/// names what to do, also `searchTools` in the general answer, so a model
/// reads `searchTools` one time (Multitool, snazafa).
enum UnknownToolHint {
    /// How every hint says a `tools.*` path is not in the catalog.
    ///
    /// The only place the phrase is written. Both branches of
    /// ``text(forFailed:suggesting:hasDiscovery:)`` build their opening from it,
    /// and `SampleSnippet`'s unknown-path feedback uses it too, so a reword
    /// moves all three together. `UnknownToolHintTests` negates against it
    /// rather than restating it: a copy in the test would go on satisfying
    /// `!output.contains(_:)` after a reword, passing for the wrong reason —
    /// the same trap this file already documents for the two closing lines.
    static let missingPathPhrase = "does not exist"

    /// How a hint says a `tools.*` path is a group of functions, and not a
    /// function a snippet can call.
    ///
    /// The only place the phrase is written, for the reason
    /// ``missingPathPhrase`` gives. The two phrases never stand in one hint:
    /// a group exists, so a hint about a group must not say that its path
    /// does not.
    static let groupCallPhrase = "is a group of functions, not a function"

    /// What answered a guess.
    enum SuggestionTier: String {
        /// The search of the catalog answered it.
        case catalogRelevance = "relevance"

        /// The search found nothing, so the hint gives the general answer (see
        /// ``generalAnswer(hasDiscovery:)``).
        case noMatch = "none"

        /// No search ran: the path is a group of the surface, and the snippet
        /// called the group object instead of one of its functions.
        case groupCall = "group"

        /// No search ran: the meaning of the guessed verb named the
        /// path — a name of ``VerbSynonyms``, or a bare verb that one group
        /// holds.
        case verbAlias = "alias"

        /// No search ran: the guess is under the name of a top-level
        /// tool of the session, which no runCode snippet can call (see
        /// ``topLevelToolNames``).
        case topLevelTool = "top-level"

        /// A member of a tool that is a function, such as `graphql.query`: the hint names the call of the function.
        case siblingFunction = "function"
    }

    /// One unknown-`tools.*`-path detection: what the model reached for,
    /// what the catalog offered back, and the text that carries the offer.
    struct Resolution {
        /// The `tools.*` path the model invented, without its `tools.`
        /// prefix.
        let imaginedPath: String

        /// What answered `imaginedPath`.
        let tier: SuggestionTier

        /// The catalog paths the hint names, best match first — empty when
        /// `tier` is `noMatch`.
        let suggestedPaths: [String]

        /// What the repairable error's closing line should tell the model to
        /// do next: always ``RepairDirective/repairSnippet``.
        let directive: RepairDirective

        /// The hint text appended to the model's repairable error.
        let text: String

        /// This detection as the metadata of one `imaginedTool` log record.
        ///
        /// A host's log is where the synonym corpus accumulates, so the
        /// record is a parsing contract rather than prose: the message is the
        /// constant `MultitoolTelemetry.LogMessage.imaginedTool`, and the
        /// three values stand under three keys. A reader gets
        /// `(imagined, suggested, tier)` back from the keys, with no parse of
        /// text. The suggestion list is an array, so that "no suggestion"
        /// reads as an empty list rather than as a missing value.
        ///
        /// Each value is a name or a fixed word: the path the model made up,
        /// the catalog paths, and one of the words of ``SuggestionTier``.
        var logMetadata: Logger.Metadata {
            [
                MultitoolTelemetry.LogMetadataKey.imaginedPath.rawValue: "\(imaginedPath)",
                MultitoolTelemetry.LogMetadataKey.suggestionTier.rawValue: "\(tier.rawValue)",
                MultitoolTelemetry.LogMetadataKey.suggestedPaths.rawValue: .array(
                    suggestedPaths.map { "\($0)" }),
            ]
        }
    }

    /// The greatest number of entries a hint names for a guess in a real group,
    /// such as `files.raed`: one page of Extras `ListPaging.defaultSize`.
    ///
    /// The source is the rule of the user that each list gives pages of
    /// `ListPaging.defaultSize` (card 01M988B2M8R3ZCWRV2Z9W21DQJ). The guess
    /// has the right group and an almost correct verb, so the entries that
    /// follow the best one are also near paths. Past the page the hint says
    /// how many entries it does not show, and where they are
    /// (``restLine(hiding:inGroup:hasDiscovery:)``), so the cut is never
    /// silent.
    private static let nearPathLimit = ListPaging.defaultSize

    /// The number of entries a hint names for a guess with no real group, such
    /// as `getItinerary`: only the best one.
    ///
    /// The source is a rule of structure, and not a count: such a guess is a
    /// synonym, and only the best entry has its meaning. An order has no
    /// absolute floor, so the entry after it is whatever ranked at all: for
    /// `getItinerary` in a travel catalog, the second entry is `getWeather`.
    /// `catalogRelevanceHintNamesOnlyItsBestMatch` holds this. The hint says
    /// where the rest is (``restLine(hiding:inGroup:hasDiscovery:)``).
    private static let synonymLimit = 1

    /// The greatest number of verbs a group-call hint names: one page of
    /// Extras `ListPaging.defaultSize`, for the source of ``nearPathLimit``.
    ///
    /// A model that called the group holds the right group already; what it
    /// lacks is the verb. Past this count the hint names how many verbs it
    /// does not show and points at `searchTools`, so a wide group never
    /// floods the error and the cut is never silent.
    private static let groupVerbLimit = ListPaging.defaultSize

    /// The character between the group and the verb of a `tools.*` path.
    private static let pathSeparator: Character = "."

    /// Resolves one failed snippet's unknown `tools.*` path, or nil when the
    /// failure has nothing to do with an unknown path.
    ///
    /// Scans `message` for `tools.<path>` references and hints on the first
    /// one naming a path the catalog does not contain. A message whose every
    /// `tools.*` reference is a real path (e.g. a mis-called existing tool)
    /// produces no hint — that error is already repairable as rendered.
    ///
    /// The result carries the ranking's own account of itself (which path
    /// was imagined, what answered it, what it offered) alongside the
    /// text, because a caller wants both: the text goes back to the model,
    /// and the account goes to the host's log.
    ///
    /// - Parameters:
    ///   - message: the thrown JS exception's message text.
    ///   - surface: the catalog to rank suggestions from.
    ///   - searcher: the searcher of the catalog, which must be indexing
    ///     exactly `surface.entries` — otherwise it can suggest a path the
    ///     snippet's own `tools.*` glue does not define.
    ///   - hasDiscovery: tells if the session has `searchTools`
    ///     (`registry.supportsSearchTools`). With no discovery, no text and no
    ///     closing line names `searchTools`.
    /// - Returns: the resolution, or nil when no unknown path was
    ///   referenced.
    static func hint(
        message: String,
        surface: APISurface,
        searcher: MetadataSearcher<APISurface.Entry>,
        hasDiscovery: Bool
    ) async -> Resolution? {
        // The two sibling paths are real bindings the preamble installs, not
        // catalog entries, so the surface alone does not know them. Without
        // this a snippet that reaches for `tools.searchTools` — which the
        // model does unprompted (task `bwk7knm`) — is told the path it just
        // used successfully does not exist.
        let knownPaths = Set(surface.entries.map(\.path)).union(MultiTool.siblingToolPaths)
        guard let failedPath = firstUnknownPath(in: message, knownPaths: knownPaths) else {
            return nil
        }
        if let topLevel = topLevelToolResolution(for: failedPath, in: surface) {
            return topLevel
        }
        if let function = siblingFunctionResolution(for: failedPath, in: surface) {
            return function
        }
        if let groupCall = groupCallResolution(
            forGroup: failedPath, in: surface, hasDiscovery: hasDiscovery)
        {
            return groupCall
        }
        if let alias = verbAliasResolution(
            for: failedPath, in: surface, hasDiscovery: hasDiscovery)
        {
            return alias
        }

        let closest = await closestEntries(to: failedPath, in: surface, using: searcher)
        return resolution(
            of: failedPath, tier: closest.entries.isEmpty ? .noMatch : .catalogRelevance,
            suggesting: closest.entries,
            rest: Rest(count: closest.total - closest.entries.count, group: closest.group),
            hasDiscovery: hasDiscovery)
    }

    /// The entries that a hint does not show, and the group where they are.
    struct Rest {
        /// The count of the entries that the hint does not show.
        let count: Int

        /// The real group of the guess, or `nil` for a guess with no real
        /// group.
        let group: String?

        /// No entry that the hint does not show.
        static let none = Rest(count: 0, group: nil)
    }

    /// The line that says how many entries a hint does not show, and where
    /// they are, or `nil` when it shows each entry.
    ///
    /// - Parameters:
    ///   - count: the count of the entries that the hint does not show.
    ///   - group: the real group of the guess, or `nil`.
    ///   - hasDiscovery: tells if the session has `searchTools`.
    /// - Returns: the line, or `nil` for a count below 1.
    static func restLine(hiding count: Int, inGroup group: String?, hasDiscovery: Bool) -> String? {
        guard count > 0 else { return nil }
        if hasDiscovery {
            return "\(count) more; searchTools gives the rest."
        }
        guard let group else {
            return "\(count) more; help() lists every tool."
        }
        return "\(count) more; docs(\"\(group)\") gives the rest."
    }

    /// The resolution of a guess that some entries answer, or that nothing
    /// answers.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - tier: what answered the guess.
    ///   - entries: the entries to name, best match first, or empty when
    ///     nothing answered.
    ///   - rest: the entries that the hint does not show.
    ///   - hasDiscovery: tells if the session has `searchTools`. With no discovery, the answer
    ///     names no `searchTools`.
    /// - Returns: the resolution.
    private static func resolution(
        of failedPath: String, tier: SuggestionTier, suggesting entries: [APISurface.Entry], rest: Rest,
        hasDiscovery: Bool
    ) -> Resolution {
        // The text of each tier names what to do, also `searchTools` in the general answer, so the
        // closing line only says to repair the snippet: `searchTools` is said one time (Multitool,
        // snazafa).
        let directive = RepairDirective.repairSnippet
        return Resolution(
            imaginedPath: failedPath,
            tier: tier,
            suggestedPaths: entries.map(\.path),
            directive: directive,
            text: text(forFailed: failedPath, suggesting: entries, rest: rest, hasDiscovery: hasDiscovery)
        )
    }

    /// The general answer for a name that is no tool of the session (Multitool snazafa): it names
    /// `searchTools` when the session has discovery, and `graphql` always. It has no table of old
    /// names: an old noun gets the same answer as each other unknown name.
    ///
    /// - Parameter hasDiscovery: tells if the session has `searchTools`.
    /// - Returns: the answer.
    static func generalAnswer(hasDiscovery: Bool) -> String {
        hasDiscovery
            ? "No tool of that name. Search the tools with searchTools, or use graphql."
            : "No tool of that name. Use graphql."
    }

    /// Resolves a call on a group object, or nil when `group` is no group of
    /// `surface`.
    ///
    /// A bare group path reaches the failure text only when the snippet
    /// called the group itself, so the surface is the whole test: the path
    /// is a group when some entry stands under it. The suggestions are the
    /// verb paths of the group in catalog order, the first ``groupVerbLimit``
    /// at most, and the text lists them as `tools.<group>.<verb>`.
    ///
    /// - Parameters:
    ///   - group: the unknown dotted path the snippet called.
    ///   - surface: the catalog whose entries may stand under `group`.
    ///   - hasDiscovery: tells if the session has `searchTools`.
    /// - Returns: the resolution, or nil when no entry stands under `group`.
    private static func groupCallResolution(
        forGroup group: String,
        in surface: APISurface,
        hasDiscovery: Bool
    ) -> Resolution? {
        let verbPaths = surface.entries.filter { $0.group == group }.map(\.path)
        guard !verbPaths.isEmpty else { return nil }
        let shown = Array(verbPaths.prefix(groupVerbLimit))
        return Resolution(
            imaginedPath: group,
            tier: .groupCall,
            suggestedPaths: shown,
            directive: .repairSnippet,
            text: groupCallText(
                forGroup: group, showing: shown, leavingOut: verbPaths.count - shown.count, hasDiscovery: hasDiscovery)
        )
    }

    /// The names of the top-level tools a host of this family gives a session
    /// beside `runCode`. A mounted one is a group of the surface (card
    /// ^xby99rh), so this hint answers only a session that does not mount it.
    ///
    /// dotask24 django__django-14534 seq 8777: `tools.agents.list()` inside
    /// runCode was told to call the `list` of the group `snapshots`, and failed twice.
    static let topLevelToolNames: Set<String> = ["agents"]

    /// Resolves a guess under the name of a top-level tool, or nil when the
    /// first name of `failedPath` is no such name or is a group of `surface`.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog whose groups are read.
    /// - Returns: the resolution, or nil.
    private static func topLevelToolResolution(for failedPath: String, in surface: APISurface) -> Resolution? {
        let name = String(failedPath.prefix { $0 != pathSeparator })
        guard topLevelToolNames.contains(name), !isGroup(name, in: surface) else {
            return nil
        }
        return Resolution(
            imaginedPath: failedPath,
            tier: .topLevelTool,
            suggestedPaths: [],
            directive: .repairSnippet,
            text: "tools.\(failedPath) \(missingPathPhrase). \(name) is a top-level tool, not a runCode group: "
                + "call the \(name) tool directly, outside runCode, and take this call out of the snippet."
        )
    }

    /// The call form of each sibling tool function of a snippet.
    private static let siblingFunctionCalls = [
        MultiTool.graphQLPath: "tools.\(MultiTool.graphQLPath)(query, variables, operationName)",
        MultiTool.runCodePath: "tools.\(MultiTool.runCodePath)(code)",
        MultiTool.searchToolsPath: "tools.\(MultiTool.searchToolsPath)(query)",
    ]

    /// The resolution of a member of a sibling tool function, for example `graphql.query`: the tool is a function,
    /// not a group, so the hint names the call of the function and no verb of another group (default24b
    /// django__django-14667: `tools.graphql.query` was told to call `tools.sessions.replyMessage`).
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog, to leave out a real group of the same name.
    /// - Returns: the resolution, or `nil` when the path is no member of a sibling tool function.
    private static func siblingFunctionResolution(for failedPath: String, in surface: APISurface) -> Resolution? {
        let name = String(failedPath.prefix { $0 != pathSeparator })
        guard name.count < failedPath.count, let call = siblingFunctionCalls[name], !isGroup(name, in: surface) else {
            return nil
        }
        return Resolution(
            imaginedPath: failedPath,
            tier: .siblingFunction,
            suggestedPaths: [],
            directive: .repairSnippet,
            text: "tools.\(failedPath) \(missingPathPhrase). tools.\(name) is a function, not a group: call "
                + "\(call).")
    }

    /// Renders the hint text for a call on a group object.
    ///
    /// - Parameters:
    ///   - group: the group the snippet called.
    ///   - shown: the verb paths the hint names, in catalog order.
    ///   - hiddenCount: the number of verbs of the group the hint does not
    ///     name. A count above zero adds a closing line that states it, so
    ///     the cut is visible and the model knows where the rest stands.
    ///   - hasDiscovery: tells if the session has `searchTools`. With no discovery, the closing
    ///     line names `docs("<group>")`, which lists each function of a group.
    /// - Returns: the hint text.
    private static func groupCallText(
        forGroup group: String, showing shown: [String], leavingOut hiddenCount: Int, hasDiscovery: Bool
    ) -> String {
        let opening = "tools.\(group) \(groupCallPhrase). Call one of its functions instead:"
        let lines = shown.map { "tools.\($0)" }
        let closing =
            hiddenCount > 0
            ? [
                hasDiscovery
                    ? "and \(hiddenCount) more. Call searchTools to see every function of tools.\(group)."
                    : "and \(hiddenCount) more. Call docs(\"\(group)\") to see every function of tools.\(group)."
            ]
            : []
        return ([opening] + lines + closing).joined(separator: "\n")
    }

    /// Resolves a made-up verb through the meaning of its name, or nil when
    /// nothing answers it.
    ///
    /// Two guesses are answered, before the search of the catalog:
    ///
    /// - A real group and a verb that the group does not have, such as
    ///   `files.grep`: a row of ``VerbSynonyms`` whose verbs hold the verb
    ///   (in any letter case, `_` and `-` ignored) answers, when its path is
    ///   in `surface`. Thus `files.grep` names `files.search` and never
    ///   `web.search`.
    /// - A bare verb with no group, such as `ls` or `execute`: a real verb
    ///   that exactly one group holds answers first, and a row of
    ///   ``VerbSynonyms`` next.
    ///
    /// A guess under a group that does not exist is read as its bare verb,
    /// thus `search.grep` names `files.search` and not `web.search`. A verb
    /// that answers nothing goes to the search of the catalog.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog whose groups and entries are read.
    ///   - hasDiscovery: tells if the session has `searchTools`.
    /// - Returns: the resolution, or nil when nothing answers `failedPath`.
    private static func verbAliasResolution(
        for failedPath: String,
        in surface: APISurface,
        hasDiscovery: Bool
    ) -> Resolution? {
        meaningMatch(for: failedPath, in: surface).map { entry in
            resolution(
                of: failedPath, tier: .verbAlias, suggesting: [entry], rest: .none, hasDiscovery: hasDiscovery)
        }
    }

    /// The entry that the meaning of `failedPath` names, or nil — see
    /// ``verbAliasResolution(for:in:hasDiscovery:)``.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog to read.
    /// - Returns: the entry, or nil.
    private static func meaningMatch(for failedPath: String, in surface: APISurface) -> APISurface.Entry? {
        // The first row whose path is in the surface — in `group` when the
        // guess names one, since one name can mean a verb of each group. A
        // guess whose group holds no such row reads every group:
        // `code.findFiles` names `files.search`.
        let synonymEntry = { (verb: String, group: String?) -> APISurface.Entry? in
            for row in VerbSynonyms.rows(for: verb) {
                if let group, !row.path.hasPrefix(group + ".") { continue }
                if let entry = surface.entries.first(where: { $0.path == row.path }) { return entry }
            }
            return nil
        }
        // A bare verb: a real verb that exactly one group holds, else a row.
        let bareVerbEntry = { (verb: String) -> APISurface.Entry? in
            let sameVerb = surface.entries.filter {
                $0.group != nil && NameMatcher.hasSameWords($0.descriptor.name, as: verb)
            }
            if sameVerb.count == 1 { return sameVerb.first }
            return synonymEntry(verb, nil)
        }
        guard let separatorIndex = failedPath.lastIndex(of: pathSeparator) else {
            return bareVerbEntry(failedPath)
        }
        let group = String(failedPath[..<separatorIndex])
        let verb = String(failedPath[failedPath.index(after: separatorIndex)...])
        guard isGroup(group, in: surface) else {
            // A made-up group: the verb is the meaning, not the group name
            // (dotask24 django__django-14534 seq 9451: `search.grep` is
            // `files.search`, not `web.search`).
            return bareVerbEntry(verb)
        }
        return synonymEntry(verb, group) ?? synonymEntry(verb, nil) ?? containedVerbEntry(in: verb, group: group, surface: surface)
    }

    /// The entry whose verb, or a synonym of it, the guessed verb holds — the
    /// longest such name wins — or nil.
    ///
    /// SWE-bench run bench24-1023b: a delete-like guess was told to call
    /// `tools.files.read`, because the group prefix makes every verb of the
    /// group resemble the guess. A guess such as `files.deleteFiles` holds
    /// the real verb `delete`, which is the meaning to answer with.
    ///
    /// - Parameters:
    ///   - verb: the guessed verb.
    ///   - group: the real group of the guess.
    ///   - surface: the catalog to read.
    /// - Returns: the entry, or nil.
    private static func containedVerbEntry(
        in verb: String, group: String, surface: APISurface
    ) -> APISurface.Entry? {
        let guess = OperationKeys.normalized(verb)
        var candidates: [(name: String, entry: APISurface.Entry)] = []
        for entry in surface.entries where entry.group == group {
            candidates.append((OperationKeys.normalized(entry.descriptor.name), entry))
            for row in VerbSynonyms.rows where row.path == entry.path {
                candidates += row.verbs.map { (OperationKeys.normalized($0), entry) }
            }
        }
        return
            candidates
            .filter { $0.name.count >= VerbSynonyms.containedVerbMinimumLength && guess.contains($0.name) }
            .max { $0.name.count < $1.name.count }?.entry
    }

    /// Renders the hint text handed back to the model.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - suggestions: the entries to name, best match first, or empty when
    ///     nothing answered the guess.
    ///   - rest: the entries that the hint does not show. A count above zero
    ///     adds a closing line that states it and where the rest is.
    ///   - hasDiscovery: tells if the session has `searchTools`, for the general answer of a guess
    ///     that nothing answers, and for the closing line of the rest.
    /// - Returns: the hint text.
    private static func text(
        forFailed failedPath: String,
        suggesting suggestions: [APISurface.Entry],
        rest: Rest,
        hasDiscovery: Bool
    ) -> String {
        guard let best = suggestions.first else {
            return "tools.\(failedPath) \(missingPathPhrase). \(generalAnswer(hasDiscovery: hasDiscovery))"
        }

        let blocks = suggestions.map { entry in
            "\(entry.block)\nExample: \(entry.qualifiedExample)"
        }
        let instruction = suggestions.count == 1
            ? "Call tools.\(best.path) instead."
            : "Call tools.\(best.path) instead, or one of the others listed."
        let closing = restLine(hiding: rest.count, inGroup: rest.group, hasDiscovery: hasDiscovery).map { [$0] } ?? []
        return "tools.\(failedPath) \(missingPathPhrase). \(instruction)\n\n"
            + (blocks + closing).joined(separator: "\n\n")
    }

    /// Extracts the first `tools.<path>` reference in `message` whose path
    /// is not a known catalog entry, or nil when every reference is real
    /// (or there are none).
    ///
    /// - Parameters:
    ///   - message: the exception message to scan.
    ///   - knownPaths: every valid `APISurface.Entry.path`.
    /// - Returns: the first unknown dotted path, without its `tools.` prefix.
    private static func firstUnknownPath(in message: String, knownPaths: Set<String>) -> String? {
        referencedToolPaths(in: message).first { !knownPaths.contains($0) }
    }

    /// Extracts every `tools.<path>` reference in `text`, in the order they
    /// appear, without their `tools.` prefix.
    ///
    /// Lexical, and deliberately so: it reads the same way whether it is
    /// handed a thrown exception's message or the model's own snippet source,
    /// which is what lets one pattern answer both "which path failed" and
    /// "did this snippet reach for anything real".
    ///
    /// Internal (not `private`), rather than duplicated, because the same
    /// question — "which `tools.*` paths does this text name" — is what
    /// `SampleSnippet`'s gate asks of a generated candidate before it will
    /// hand it to the model. One pattern, one answer, whether the text is a
    /// thrown message, the model's own snippet, or a generated one.
    ///
    /// - Parameter text: the exception message or snippet source to scan.
    /// - Returns: the referenced dotted paths, duplicates included.
    static func referencedToolPaths(in text: String) -> [String] {
        let pattern = /tools\.([A-Za-z_$][A-Za-z0-9_$]*(?:\.[A-Za-z_$][A-Za-z0-9_$]*)*)/
        return text.matches(of: pattern).map { String($0.1) }
    }

    /// The entries that the search of the catalog puts first for `failedPath`,
    /// in the order of the search.
    ///
    /// The text of the search and the number of entries depend on the group of the guess, because the
    /// two kinds of guess are wrong in different ways:
    ///
    /// - **The group is real**, such as `files.raed`: the model knows the
    ///   catalog and wrote the path almost correctly. The text is the path as
    ///   it is, so the trigram signal compares it with the paths. As words,
    ///   the group name alone would find each entry that speaks of "files".
    /// - **There is no such group**, such as `process.spawn` or
    ///   `getItinerary`: the guess is a description of the work. The text is
    ///   its words, so the word signal and the embedder compare them with the
    ///   descriptions.
    ///
    /// A guess in a real group gets only the verbs of that group: the model
    /// asked for that group, and a verb of another tool is not a near path.
    ///
    /// A guess that asks a question is never sent to a verb that writes
    /// (forgive24 django__django-13447: `files.exists` got `files.edit`).
    ///
    /// An error of the search gives no entry: the hint is decoration on an
    /// error that the model can already repair, and a thrown tool error would
    /// lose that repair. The error goes to one log record, so that a host sees
    /// why the hint has no guess.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog whose groups are read.
    ///   - searcher: the searcher over `surface.entries`.
    /// - Returns: the entries, or none when the search found none; the count
    ///   of each match of the search; and the real group of the guess, or
    ///   `nil`.
    private static func closestEntries(
        to failedPath: String,
        in surface: APISurface,
        using searcher: MetadataSearcher<APISurface.Entry>
    ) async -> (entries: [APISurface.Entry], total: Int, group: String?) {
        let words = failedPath.split(separator: pathSeparator)
        let group = words.dropLast().joined(separator: String(pathSeparator))
        let hasRealGroup = isGroup(group, in: surface)
        let text = hasRealGroup ? failedPath : words.joined(separator: " ")
        let asks = asksAQuestion(failedPath)
        let limit = hasRealGroup ? nearPathLimit : synonymLimit
        // The group is a test of the path in `visible:`, and not a `filter:`
        // query: a filter needs a metadata key for the group, and that key
        // would add a short text to each entry and change the ranking of each
        // search. The registry applies the two at the same place, before the
        // rank and the limit.
        let groupPrefix = group + String(pathSeparator)
        do {
            let page = try await searcher.page(forPlainText: text, limit: limit) { path in
                (!hasRealGroup || path.hasPrefix(groupPrefix)) && (!asks || !writes(path))
            }
            return (page.entries, page.total, hasRealGroup ? group : nil)
        } catch {
            MultitoolTelemetry.logger.log(
                .hintSearchFailed, level: .notice,
                metadata: MultitoolTelemetry.errorMetadata(of: error)
                    .merging([MultitoolTelemetry.LogMetadataKey.imaginedPath.rawValue: "\(failedPath)"]) { $1 })
            return ([], 0, nil)
        }
    }

    /// Whether a name is a group of the catalog: the group of at least one
    /// entry.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - surface: The catalog.
    /// - Returns: `true` when an entry has the group `name`.
    static func isGroup(_ name: String, in surface: APISurface) -> Bool {
        surface.entries.contains { $0.group == name }
    }

    /// The first words of a verb that asks a question about what is there.
    private static let questionWords = [
        "is", "has", "can", "does", "exists", "exist", "check", "stat", "get", "read", "list", "find",
        "search", "show", "view", "count", "lookup", "contains",
    ]

    /// The first words of a verb that changes something.
    private static let writeWords = [
        "write", "edit", "patch", "delete", "remove", "make", "create", "set", "update", "rename",
        "move", "reset", "rollback", "append", "insert", "replace", "apply",
    ]

    /// Whether the last segment of `path` begins with one of `words`, ending
    /// there or at a capital letter: `isFile` begins with `is`, `install`
    /// does not.
    private static func begins(_ path: String, withOneOf words: [String]) -> Bool {
        let verb = path.split(separator: ".").last.map(String.init) ?? path
        return words.contains { word in
            guard verb.lowercased().hasPrefix(word) else { return false }
            let rest = verb.dropFirst(word.count)
            return rest.first.map { $0.isUppercase || $0 == "_" } ?? true
        }
    }

    /// Whether the guessed `path` asks a question, such as `files.exists`.
    private static func asksAQuestion(_ path: String) -> Bool { begins(path, withOneOf: questionWords) }

    /// Whether the verb at `path` changes something, such as `files.edit`.
    private static func writes(_ path: String) -> Bool { begins(path, withOneOf: writeWords) }
}
