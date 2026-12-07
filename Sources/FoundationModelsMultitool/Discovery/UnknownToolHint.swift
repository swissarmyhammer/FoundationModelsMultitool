import Foundation
import FoundationModelsMetadataRegistry
import Logging

/// Builds the did-you-mean repair hint appended to a `runCode` error when a
/// snippet called a `tools.*` path that does not exist.
///
/// The wrong-guess moment is the highest-leverage point in the whole
/// search-then-call interaction: a model that invents `tools.getItinerary`
/// and receives only JavaScriptCore's bare `TypeError` routinely gives up —
/// narrating a plan or fabricating an answer instead of repairing. This
/// type turns that dead end into a ramp: it extracts the failed path from
/// the exception message, ranks the catalog's real entries against it, and
/// renders the closest matches in the same signature-plus-example block
/// format `searchTools` results use — so the repair material is already in the
/// exact shape the model knows how to call.
///
/// Ranking runs in two tiers, in this order:
///
/// 1. **Name resemblance** — case-insensitive containment in either
///    direction, with character-trigram overlap as its own fallback. Exact
///    and free, and it settles the common guess: `getWeatherForecast`
///    contains `getWeather`, `getTemperature.getCurrent` contains
///    `getTemperature`.
/// 2. **Catalog relevance** — the same `MetadataSearcher` ranking `searchTools`
///    matches an intent to tools with, over the same entries. This tier
///    exists because name resemblance has a hard ceiling: a guess can be a
///    perfectly reasonable synonym of a real entry and still share almost no
///    characters with it. `getItinerary` against a catalog holding `getTrip`
///    is the worked case — containment fails in both directions and trigram
///    Jaccard is ≈0.07, so tier 1 rejects it as noise, while the entry's
///    rendered block — which is what the searcher ranks — says "the cities on
///    the user's current trip, in itinerary order". Lowering tier 1's
///    threshold to reach that would admit genuine noise everywhere else;
///    ranking by what an entry is *for* reaches it directly.
///
///    The evidence originally recorded here was a real-model run guessing
///    `getTrip` against a `tripCities` fixture. The human ruling of
///    2026-08-07 (task `tkrdwb8`) reclassified that run: ten of the twelve
///    tools mounted alongside it were verbNoun, so the model was inferring
///    the catalog's convention correctly and the fixture was the outlier.
///    That specific evidence is withdrawn. The tier stands on the general
///    case above — real host catalogs do mix conventions, and a synonym is
///    not a spelling mistake.
///
/// Tier 2 runs only when tier 1 finds nothing, so every guess that already
/// resolved by name resolves identically, and it runs retrieval-only — no
/// selection tier, so repairing a wrong guess costs no generation. It ranks
/// with the bundle's embedder when the host gave one, one query embed per
/// hint.
///
/// One failure stands before both tiers. A model that knows an operation
/// tool by its fused form calls the group object itself —
/// `tools.notes({ op: "tag note", ... })` — and JavaScriptCore answers that
/// `tools.notes` is not a function. The path is real: it is the group the
/// registry mounts the verbs under. Neither tier is the right answer for it.
/// Tier 1 would say the group does not exist and score every verb under it
/// alike, because each verb path contains the group name. So `hint(...)`
/// reads the group off the surface first and lists its verbs as
/// `tools.<group>.<verb>`, the first ``groupVerbLimit`` at most — see
/// ``groupCallResolution(forGroup:in:snippet:knownPaths:)``.
///
/// A second failure also stands before both tiers: a real group and a verb
/// that the group does not have, such as `tools.files.find`. Tier 1 compares
/// the whole dotted path, so the shared group prefix gives every verb of the
/// group trigrams in common with the guess. Each verb of the group then
/// clears `similarityThreshold`, and tier 2 never runs. Measured on
/// 2026-10-05 (task `^dj4egen`) over the files, shell and `code_context`
/// verbs of a SWE-bench agent: `code_context.listFiles` got
/// `code_context.listSymbols`, and `files.find` got `files.read` first. The
/// prefix must stay in tier 1, because it is what settles a spelling mistake:
/// `files.raed` scores 0.56 against `files.read` on the whole path, and 0 on
/// the verb alone.
///
/// The research of that task chose a small alias table for this case —
/// ``VerbSynonyms``, see ``verbAliasResolution(for:in:snippet:knownPaths:)``.
/// It rejected a cross-group tier 2 on the verb words: with no embedder,
/// "list files" ranked `code_context.listSymbols` and then `files.grep`
/// above `files.glob`, and "find" ranked `files.edit` first, because its
/// description speaks of find and replace. Since SWE-bench run bench24-1023b
/// the `tools.*` preamble also binds most rows as callable aliases ("Postel's
/// rule"), thus a hint answers only a row that is not bound — a rollback —
/// a made-up verb that holds a real one (`files.deleteFiles`), or a host
/// whose snippet reached a name another way. A guess under a group that does not exist (`bash.run`) keeps the
/// ranked tiers.
///
/// Alongside the suggestions, a resolution carries a ``RepairDirective`` —
/// what the error's closing line should tell the model to do next. The
/// suggestions answer "which function did you mean"; the directive answers
/// the prior question, "is guessing again worth anything here at all". See
/// `repairDirective(tier:snippet:knownPaths:)`.
enum UnknownToolHint {
    /// How every hint says a `tools.*` path is not in the catalog.
    ///
    /// The only place the phrase is written. Both branches of
    /// ``text(forFailed:suggesting:directive:)`` build their opening from it,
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

    /// Which of the ranking tiers answered a guess.
    enum SuggestionTier: String {
        /// Tier 1 answered it — some catalog name resembles the guess.
        case nameResemblance = "resemblance"

        /// Tier 1 found nothing and tier 2 answered it — no catalog name
        /// resembles the guess, but an entry's rendered block does.
        case catalogRelevance = "relevance"

        /// Neither tier answered it, so the hint steers back to `searchTools`.
        case noMatch = "none"

        /// No tier ran: the path is a group of the surface, and the snippet
        /// called the group object instead of one of its functions.
        case groupCall = "group"

        /// No ranking tier ran: the meaning of the guessed verb named the
        /// path — a name of ``VerbSynonyms``, or a bare verb that one group
        /// holds.
        case verbAlias = "alias"

        /// No ranking tier ran: the guess is under the name of a top-level
        /// tool of the session, which no runCode snippet can call (see
        /// ``topLevelToolNames``).
        case topLevelTool = "top-level"
    }

    /// One unknown-`tools.*`-path detection: what the model reached for,
    /// what the catalog offered back, and the text that carries the offer.
    struct Resolution {
        /// The `tools.*` path the model invented, without its `tools.`
        /// prefix.
        let imaginedPath: String

        /// Which tier answered `imaginedPath`.
        let tier: SuggestionTier

        /// The catalog paths the hint names, best match first — empty when
        /// `tier` is `noMatch`.
        let suggestedPaths: [String]

        /// What the repairable error's closing line should tell the model to
        /// do next — see `repairDirective(tier:snippet:knownPaths:)`.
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
        /// the catalog paths, and one of the five tier words.
        var logMetadata: Logger.Metadata {
            [
                MultitoolTelemetry.LogMetadataKey.imaginedPath.rawValue: "\(imaginedPath)",
                MultitoolTelemetry.LogMetadataKey.suggestionTier.rawValue: "\(tier.rawValue)",
                MultitoolTelemetry.LogMetadataKey.suggestedPaths.rawValue: .array(
                    suggestedPaths.map { "\($0)" }),
            ]
        }
    }

    /// The maximum number of name-resemblance matches a hint shows: one page
    /// of ``SuggestionList``.
    private static let resemblanceSuggestionLimit = SuggestionList.pageSize

    /// The number of catalog-relevance matches a hint shows — exactly the
    /// best one.
    ///
    /// This limit is the cut, not a description of what the ranking produces.
    /// Asked for its full ranking, the searcher answers a `getItinerary` guess
    /// against a five-tool travel catalog with `["getTrip", "getWeather"]` and
    /// nothing further, however high the limit goes (measured 2026-08-07): the
    /// right entry first, then one that has nothing to do with looking up a
    /// trip. Passing 1 here is what drops the runner-up, so a hint built from
    /// this tier names one entry — which is what
    /// `catalogRelevanceHintNamesOnlyItsBestMatch` asserts.
    ///
    /// Tier 1 can afford a list because every entry it returns cleared
    /// `similarityThreshold`; tier 2's ranking is relative, with no absolute
    /// floor, so its runners-up are simply whatever ranked at all — and naming
    /// them hands a model that just guessed a function name more names to
    /// guess.
    private static let relevanceSuggestionLimit = 1

    /// The greatest number of verbs a group-call hint names: one page of
    /// ``SuggestionList``.
    ///
    /// A model that called the group holds the right group already; what it
    /// lacks is the verb. Past this count the hint names how many verbs it
    /// does not show and points at `searchTools`, so a wide group never floods
    /// the error and the cut is never silent.
    private static let groupVerbLimit = SuggestionList.pageSize

    /// The minimum name-resemblance score for an entry to count as a close
    /// match at all — below this, tier 1 has nothing and ranking falls
    /// through to catalog relevance.
    private static let similarityThreshold = 0.2

    /// The character-window width `trigrams(of:)` splits a name into — the
    /// "tri" in trigram, and what makes `trigramSimilarity(_:_:)` a trigram
    /// overlap rather than an n-gram overlap at some other width.
    private static let trigramLength = 3

    /// The characters that separate words inside a `tools.*` path: the dotted
    /// path's own separator, plus the two non-alphanumeric characters a
    /// JavaScript identifier may contain (`referencedToolPaths(in:)`'s
    /// pattern).
    private static let wordSeparators: Set<Character> = [".", "_", "$"]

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
    /// was imagined, which tier answered it, what it offered) alongside the
    /// text, because a caller wants both: the text goes back to the model,
    /// and the account goes to the host's log.
    ///
    /// - Parameters:
    ///   - message: the thrown JS exception's message text.
    ///   - snippet: the model's own `runCode` source, without the `tools.*`
    ///     glue preamble — read to decide the directive, never to rank.
    ///   - surface: the catalog to rank suggestions from.
    ///   - searcher: the catalog-relevance ranker, which must be indexing
    ///     exactly `surface.entries` — otherwise tier 2 can suggest a path
    ///     the snippet's own `tools.*` glue does not define.
    /// - Returns: the resolution, or nil when no unknown path was
    ///   referenced.
    static func hint(
        message: String,
        snippet: String,
        surface: APISurface,
        searcher: MetadataSearcher<APISurface.Entry>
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
        if let groupCall = groupCallResolution(forGroup: failedPath, in: surface, snippet: snippet, knownPaths: knownPaths) {
            return groupCall
        }
        if let alias = verbAliasResolution(for: failedPath, in: surface, snippet: snippet, knownPaths: knownPaths) {
            return alias
        }

        let ranked = await closestEntries(to: failedPath, in: surface, using: searcher)
        let directive = repairDirective(tier: ranked.tier, snippet: snippet, knownPaths: knownPaths)
        return Resolution(
            imaginedPath: failedPath,
            tier: ranked.tier,
            suggestedPaths: ranked.entries.map(\.path),
            directive: directive,
            text: text(forFailed: failedPath, suggesting: ranked.entries, directive: directive)
        )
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
    ///   - snippet: the model's own `runCode` source, read to decide the
    ///     directive.
    ///   - knownPaths: every valid `APISurface.Entry.path`.
    /// - Returns: the resolution, or nil when no entry stands under `group`.
    private static func groupCallResolution(
        forGroup group: String,
        in surface: APISurface,
        snippet: String,
        knownPaths: Set<String>
    ) -> Resolution? {
        let verbPaths = surface.entries.filter { $0.group == group }.map(\.path)
        guard !verbPaths.isEmpty else { return nil }
        let shown = Array(verbPaths.prefix(groupVerbLimit))
        return Resolution(
            imaginedPath: group,
            tier: .groupCall,
            suggestedPaths: shown,
            directive: repairDirective(tier: .groupCall, snippet: snippet, knownPaths: knownPaths),
            text: groupCallText(forGroup: group, showing: shown, leavingOut: verbPaths.count - shown.count)
        )
    }

    /// The names of the top-level tools a host of this family gives a session
    /// beside `runCode`, which a snippet cannot reach under `tools.*`.
    ///
    /// dotask24 django__django-14534 seq 8777: `tools.agents.list()` inside
    /// runCode was told to call `tools.snapshots.list`, and failed twice.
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
        guard topLevelToolNames.contains(name), !surface.entries.contains(where: { $0.group == name }) else {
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

    /// Renders the hint text for a call on a group object.
    ///
    /// - Parameters:
    ///   - group: the group the snippet called.
    ///   - shown: the verb paths the hint names, in catalog order.
    ///   - hiddenCount: the number of verbs of the group the hint does not
    ///     name. A count above zero adds a closing line that states it, so
    ///     the cut is visible and the model knows where the rest stands.
    /// - Returns: the hint text.
    private static func groupCallText(forGroup group: String, showing shown: [String], leavingOut hiddenCount: Int) -> String {
        let opening = "tools.\(group) \(groupCallPhrase). Call one of its functions instead:"
        let lines = shown.map { "tools.\($0)" }
        let closing =
            hiddenCount > 0
            ? ["and \(hiddenCount) more. Call searchTools to see every function of tools.\(group)."]
            : []
        return ([opening] + lines + closing).joined(separator: "\n")
    }

    /// Resolves a made-up verb through the meaning of its name, or nil when
    /// nothing answers it.
    ///
    /// Two guesses are answered, before any name distance is measured:
    ///
    /// - A real group and a verb that the group does not have, such as
    ///   `files.search`: a row of ``VerbSynonyms`` whose verbs hold the verb
    ///   (in any letter case, `_` and `-` ignored) answers, when its path is
    ///   in `surface`. Thus `files.search` names `files.grep` and never
    ///   `web.search`, whose name is closer.
    /// - A bare verb with no group, such as `ls` or `execute`: a real verb
    ///   that exactly one group holds answers first, and a row of
    ///   ``VerbSynonyms`` next.
    ///
    /// A guess under a group that does not exist is read as its bare verb,
    /// thus `search.grep` names `files.grep` and not `web.search`. A verb
    /// that answers nothing keeps the ranked tiers.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog whose groups and entries are read.
    ///   - snippet: the model's own `runCode` source, read to decide the
    ///     directive.
    ///   - knownPaths: every valid `APISurface.Entry.path`.
    /// - Returns: the resolution, or nil when nothing answers `failedPath`.
    private static func verbAliasResolution(
        for failedPath: String,
        in surface: APISurface,
        snippet: String,
        knownPaths: Set<String>
    ) -> Resolution? {
        guard let entry = meaningMatch(for: failedPath, in: surface) else { return nil }
        let directive = repairDirective(tier: .verbAlias, snippet: snippet, knownPaths: knownPaths)
        return Resolution(
            imaginedPath: failedPath,
            tier: .verbAlias,
            suggestedPaths: [entry.path],
            directive: directive,
            text: text(forFailed: failedPath, suggesting: [entry], directive: directive)
        )
    }

    /// The entry that the meaning of `failedPath` names, or nil — see
    /// ``verbAliasResolution(for:in:snippet:knownPaths:)``.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog to read.
    /// - Returns: the entry, or nil.
    private static func meaningMatch(for failedPath: String, in surface: APISurface) -> APISurface.Entry? {
        // The first row whose path is in the surface — in `group` when the
        // guess names one, since one name can mean a verb of each group. A
        // guess whose group holds no such row reads every group:
        // `code_context.listFiles` names `files.glob`.
        let synonymEntry = { (verb: String, group: String?) -> APISurface.Entry? in
            for row in VerbSynonyms.rows(for: verb) {
                if let group, !row.path.hasPrefix(group + ".") { continue }
                if let entry = surface.entries.first(where: { $0.path == row.path }) { return entry }
            }
            return nil
        }
        // A bare verb: a real verb that exactly one group holds, else a row.
        let bareVerbEntry = { (verb: String) -> APISurface.Entry? in
            let name = VerbSynonyms.normalized(verb)
            let sameVerb = surface.entries.filter {
                $0.group != nil && VerbSynonyms.normalized($0.descriptor.name) == name
            }
            if sameVerb.count == 1 { return sameVerb.first }
            return synonymEntry(verb, nil)
        }
        guard let separatorIndex = failedPath.lastIndex(of: pathSeparator) else {
            return bareVerbEntry(failedPath)
        }
        let group = String(failedPath[..<separatorIndex])
        let verb = String(failedPath[failedPath.index(after: separatorIndex)...])
        guard surface.entries.contains(where: { $0.group == group }) else {
            // A made-up group: the verb is the meaning, not the group name
            // (dotask24 django__django-14534 seq 9451: `search.grep` is
            // `files.grep`, not `web.search`).
            return bareVerbEntry(verb)
        }
        return synonymEntry(verb, group) ?? synonymEntry(verb, nil) ?? containedVerbEntry(in: verb, group: group, surface: surface)
    }

    /// The shortest name a verb or a synonym of ``VerbSynonyms`` must have
    /// for ``containedVerbEntry(in:group:surface:)`` to read it inside a
    /// guess. Shorter names (`rm`, `del`) stand inside too many words.
    private static let containedVerbMinimumLength = 4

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
        let guess = VerbSynonyms.normalized(verb)
        var candidates: [(name: String, entry: APISurface.Entry)] = []
        for entry in surface.entries where entry.group == group {
            candidates.append((VerbSynonyms.normalized(entry.descriptor.name), entry))
            for row in VerbSynonyms.rows where row.path == entry.path {
                candidates += row.verbs.map { ($0, entry) }
            }
        }
        return
            candidates
            .filter { $0.name.count >= containedVerbMinimumLength && guess.contains($0.name) }
            .max { $0.name.count < $1.name.count }?.entry
    }

    /// Decides what the repairable error should tell the model to do next.
    ///
    /// Discovery is named only where repairing cannot work: a guess no tier
    /// could answer, written in a snippet that reached for nothing the
    /// catalog defines. Both halves are load-bearing. A guess that resolved
    /// to a near match already has its repair material in hand, and a snippet
    /// that also names a real path proves the model is holding real names
    /// already — in both cases the snippet is the thing to fix, and steering
    /// to `searchTools` would send a working session backwards.
    ///
    /// Note what this does *not* read: whether `searchTools` was actually called
    /// this session. `SearchToolsTool` is a separate `Tool` a host mounts (or
    /// does not mount) independently, holding no session state and touching
    /// no `ToolContext`, so that fact is not reachable here without new
    /// cross-tool coupling. The snippet's own paths are the observable
    /// proxy — weaker, because a model can hold a real name without having
    /// searched, and that is exactly the case this leaves alone.
    ///
    /// - Parameters:
    ///   - tier: which tier answered the failed guess.
    ///   - snippet: the model's own `runCode` source.
    ///   - knownPaths: every valid `APISurface.Entry.path`.
    /// - Returns: the directive the error's closing line renders.
    private static func repairDirective(
        tier: SuggestionTier,
        snippet: String,
        knownPaths: Set<String>
    ) -> RepairDirective {
        guard tier == .noMatch else { return .repairSnippet }
        let reached = referencedToolPaths(in: snippet).contains { knownPaths.contains($0) }
        return reached ? .repairSnippet : .discoverFunctions
    }

    /// Renders the hint text handed back to the model.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - suggestions: the entries to name, best match first, or empty when
    ///     no tier could answer the guess.
    ///   - directive: what the error's closing line will already tell the
    ///     model to do, so the no-suggestion branches lead into that closing
    ///     line instead of competing with it.
    /// - Returns: the hint text.
    private static func text(
        forFailed failedPath: String,
        suggesting suggestions: [APISurface.Entry],
        directive: RepairDirective
    ) -> String {
        guard !suggestions.isEmpty else {
            let opening = "tools.\(failedPath) \(missingPathPhrase), and nothing close matches. "
            switch directive {
            case .repairSnippet:
                return opening + "Call searchTools for the real path, then rewrite that call."
            case .discoverFunctions:
                return opening + "No function name this snippet used is in the catalog."
            }
        }

        let blocks = suggestions.map { entry in
            "\(entry.block)\nExample: \(entry.qualifiedExample)"
        }
        let instruction = suggestions.count == 1
            ? "Call tools.\(suggestions[0].path) instead."
            : "Call tools.\(suggestions[0].path) instead, or one of the others listed."
        return "tools.\(failedPath) \(missingPathPhrase). \(instruction)\n\n"
            + blocks.joined(separator: "\n\n")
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

    /// Ranks the catalog's entries against `failedPath`, best match first,
    /// and reports which tier produced the ranking.
    ///
    /// Runs the two tiers described on the type: name resemblance first,
    /// catalog relevance only when name resemblance found nothing.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog to rank.
    ///   - searcher: the catalog-relevance ranker over `surface.entries`.
    /// - Returns: the answering tier and the entries to suggest, best match
    ///   first — `noMatch` and an empty list when neither tier found
    ///   anything worth naming.
    private static func closestEntries(
        to failedPath: String,
        in surface: APISurface,
        using searcher: MetadataSearcher<APISurface.Entry>
    ) async -> (tier: SuggestionTier, entries: [APISurface.Entry]) {
        // A guess that asks a question is never sent to a verb that writes
        // (forgive24 django__django-13447: `files.exists` got `files.edit`).
        let asks = asksAQuestion(failedPath)
        let fitting = { (entry: APISurface.Entry) in !asks || !writes(entry.path) }
        let byName = entriesResemblingName(of: failedPath, in: surface).filter(fitting)
        guard byName.isEmpty else { return (.nameResemblance, byName) }
        let byRelevance = await entriesRelevantTo(failedPath, using: searcher).filter(fitting)
        return (byRelevance.isEmpty ? .noMatch : .catalogRelevance, byRelevance)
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

    /// Ranks the catalog's entries by name resemblance to `failedPath` and
    /// returns the closest few above `similarityThreshold` — the hint's
    /// tier 1.
    ///
    /// Resemblance is deterministic and dependency-free: case-insensitive
    /// containment in either direction (an invented `getCitiesVisited`
    /// contains the real `getCities`; an invented
    /// `getTemperature.getCurrent` contains the real `getTemperature`)
    /// scores highest, with character-trigram overlap as the
    /// general fallback for guesses that share word stems without
    /// containing each other.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - surface: the catalog to rank.
    /// - Returns: up to `resemblanceSuggestionLimit` entries, best match
    ///   first.
    private static func entriesResemblingName(
        of failedPath: String,
        in surface: APISurface
    ) -> [APISurface.Entry] {
        let failed = failedPath.lowercased()
        let scored: [(entry: APISurface.Entry, score: Double)] = surface.entries.compactMap { entry in
            let candidate = entry.path.lowercased()
            let containment = failed.contains(candidate) || candidate.contains(failed) ? 1.0 : 0.0
            let score = max(containment, trigramSimilarity(failed, candidate))
            return score >= similarityThreshold ? (entry, score) : nil
        }
        return
            scored
            .sorted { $0.score > $1.score }
            .prefix(resemblanceSuggestionLimit)
            .map(\.entry)
    }

    /// Ranks the catalog's entries by how relevant they are to what
    /// `failedPath` was reaching for — the hint's tier 2.
    ///
    /// Forwards to the same `MetadataSearcher` ranking `searchTools` answers
    /// with, so a wrong guess is resolved by the one ranking the catalog
    /// already trusts rather than by a second, hint-only notion of "close".
    /// The searcher's contract is a plain-language intent, so the identifier
    /// is spelled out as words first (see `intent(spelling:)`).
    ///
    /// A ranking failure yields no suggestions rather than propagating: the
    /// hint is decoration on an already-repairable error, and turning a
    /// snippet the model can fix into a thrown tool error would lose the
    /// repair entirely. Unreachable in practice — `search(intent:limit:)`
    /// only throws when asked for a selection tier that was never configured,
    /// and this searcher is retrieval-only.
    ///
    /// - Parameters:
    ///   - failedPath: the unknown dotted path the snippet called.
    ///   - searcher: the catalog-relevance ranker.
    /// - Returns: the `relevanceSuggestionLimit` best-ranked entries.
    private static func entriesRelevantTo(
        _ failedPath: String,
        using searcher: MetadataSearcher<APISurface.Entry>
    ) async -> [APISurface.Entry] {
        let intent = intent(spelling: failedPath)
        let matches = try? await searcher.search(intent: intent, limit: relevanceSuggestionLimit)
        return (matches ?? []).map(\.item)
    }

    /// Spells a dotted, camel-cased `tools.*` path out as the plain-language
    /// intent the searcher's ranking signals tokenize.
    ///
    /// `getItinerary` is an identifier, not a query: as one token it shares
    /// nothing with an entry whose description reads "the cities on the
    /// user's current trip, in itinerary order", while `get itinerary`
    /// matches on `itinerary` directly.
    /// This is query formulation for the searcher's documented input, not a
    /// scoring rule of its own — the ranking stays entirely the searcher's.
    ///
    /// - Parameter failedPath: the unknown dotted path the snippet called.
    /// - Returns: the path's words, lowercased and space-separated.
    private static func intent(spelling failedPath: String) -> String {
        var words: [String] = []
        var word = ""
        for character in failedPath {
            switch wordBoundary(at: character, continuing: word) {
            case .separator:
                words.append(word)
                word = ""
            case .wordStart:
                words.append(word)
                word = String(character)
            case .continuation:
                word.append(character)
            }
        }
        words.append(word)
        return words.filter { !$0.isEmpty }.joined(separator: " ").lowercased()
    }

    /// What one character of a dotted, camel-cased `tools.*` path does to the
    /// word `intent(spelling:)` is accumulating.
    private enum WordBoundary {
        /// A `wordSeparators` character: it closes the word before it and is
        /// part of no word itself.
        case separator

        /// The first character of a new word — where camel case splits.
        case wordStart

        /// A character that continues the word being accumulated.
        case continuation
    }

    /// Classifies one character of a dotted, camel-cased path by the word
    /// boundary it introduces.
    ///
    /// Separate from `intent(spelling:)`'s loop so that deciding *what* a
    /// character is stays apart from acting on it: the loop reads as the three
    /// things that can happen to the word being accumulated, and this reads as
    /// the classification alone.
    ///
    /// - Parameters:
    ///   - character: the character to classify.
    ///   - word: the word accumulated so far, which is what decides whether an
    ///     uppercase character starts a new word or is simply the first
    ///     character of the current one.
    /// - Returns: the boundary `character` introduces.
    private static func wordBoundary(at character: Character, continuing word: String) -> WordBoundary {
        if wordSeparators.contains(character) { return .separator }
        return character.isUppercase && !word.isEmpty ? .wordStart : .continuation
    }

    /// Computes the Jaccard similarity of the two strings' character
    /// trigram sets, in 0...1.
    ///
    /// - Parameters:
    ///   - a: one lowercased name.
    ///   - b: the other lowercased name.
    /// - Returns: `|trigrams(a) ∩ trigrams(b)| / |trigrams(a) ∪ trigrams(b)|`,
    ///   or 0 when either name is too short to have a trigram.
    private static func trigramSimilarity(_ a: String, _ b: String) -> Double {
        let trigramsA = trigrams(of: a)
        let trigramsB = trigrams(of: b)
        guard !trigramsA.isEmpty, !trigramsB.isEmpty else { return 0 }
        let intersection = trigramsA.intersection(trigramsB).count
        let union = trigramsA.union(trigramsB).count
        return Double(intersection) / Double(union)
    }

    /// Splits `text` into its set of `trigramLength`-character substrings.
    ///
    /// - Parameter text: the (lowercased) name to split.
    /// - Returns: every consecutive `trigramLength`-character window in `text`.
    private static func trigrams(of text: String) -> Set<String> {
        let characters = Array(text)
        guard characters.count >= trigramLength else { return [] }
        return Set(
            (0...(characters.count - trigramLength)).map {
                String(characters[$0..<($0 + trigramLength)])
            }
        )
    }
}
