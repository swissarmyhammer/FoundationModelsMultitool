import Foundation
import FoundationModels
import FoundationModelsMetadataRegistry
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the did-you-mean repair hint: when a snippet calls a
/// `tools.*` path (or bare function) that does not exist, the rendered
/// error steers the model to the closest real catalog entries — turning
/// the wrong-guess dead end into a self-repair ramp — instead of leaving
/// only JavaScriptCore's bare `TypeError` text.
@Suite("UnknownToolHint")
struct UnknownToolHintTests {
    // MARK: - The two closing lines, read from the directive that renders them

    /// The closing line a repairable error carries when the snippet is worth
    /// fixing where it stands.
    ///
    /// Read off `RepairDirective` rather than spelled out again. A copy of
    /// the wording here would go on satisfying this file's negative
    /// expectations — `!output.contains(_:)` — after the shipped line was
    /// reworded, because output that no longer carries the old text passes
    /// them for the wrong reason.
    private static let repairClosing = RepairDirective.repairSnippet.closingLine

    /// The closing line that sends a model to `searchTools`. No hint carries it
    /// now: the general answer names `searchTools`, so the closing line only
    /// says to repair the snippet, and a model reads `searchTools` one time
    /// (Multitool, snazafa). The tests check that it is absent.
    ///
    /// Read off `RepairDirective` for the same reason as `repairClosing`.
    /// The closing line of the removed discovery directive, which no error may give now.
    private static let discoveryClosing = "Call searchTools to get the real function names"

    /// How a hint says a `tools.*` path is not in the catalog.
    ///
    /// Read off `UnknownToolHint` for the same reason as the two closing
    /// lines, and it matters more here: the two expectations that use it are
    /// negative, so a copy would not fail loudly after a reword — it would
    /// quietly hold forever, whether or not the branch it rules out ran.
    private static let missingPathPhrase = UnknownToolHint.missingPathPhrase

    // MARK: - Unknown tools.* path: closest real path suggested

    /// A guess whose suggestion cannot be read out of the failed-path echo.
    ///
    /// Every hint opens with `tools.<the guess>` followed by
    /// ``UnknownToolHint/missingPathPhrase``, so asserting
    /// that the output contains the *suggested* name passes on that echo alone
    /// whenever the guess spells the real name inside itself. The tests below
    /// assert on
    /// the rendered `declare function` line instead: that text appears only in
    /// a real suggestion block.
    private static let citiesGuess = "getCitiesVisited"

    @Test("calling an unknown tools.* name suggests the closest real path")
    func unknownToolsCallSuggestsClosestRealPath() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .addTool(TempTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return tools.\(Self.citiesGuess)();")
        )

        #expect(output.contains("tools.\(Self.citiesGuess) \(Self.missingPathPhrase)"))
        #expect(output.contains("declare function getCities("))
        #expect(output.contains(Self.repairClosing))
    }

    // MARK: - Invented sub-path on a real tool

    @Test("calling an invented sub-path on a real tool suggests the real tool itself")
    func inventedSubPathSuggestsTheRealTool() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(TempTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return tools.getTemperature.getCurrent({ city: 'ATX' });")
        )

        #expect(output.contains("tools.getTemperature.getCurrent \(Self.missingPathPhrase)"))
        #expect(output.contains("declare function getTemperature("))
    }

    // MARK: - Wrong guesses against a realistic verbNoun catalog

    /// A realistic travel catalog for the ranking tests: two tools a
    /// trip-shaped guess could be reaching for, plus the trip-adjacent
    /// entries that genuinely compete with `getTrip` for one.
    ///
    /// Every name is verbNoun, the convention a real host catalog is
    /// consistent about. These tests previously ran against `weather` and
    /// `tripCities`, and graded `getTrip`/`getWeather` as invented names —
    /// but the human ruling of 2026-08-07 (task `tkrdwb8`) established that
    /// those were the model correctly inferring the catalog's dominant
    /// convention against two fixtures that broke it. With the fixtures
    /// following the convention, both guesses are real names, so the tests
    /// below are re-based on names that are genuinely absent.
    ///
    /// - Returns: the tools to build the ranking registry over.
    private static func travelCatalog() -> [any Tool] {
        [
            CatalogEntryTool(
                name: "getWeather",
                description: "Current weather for a city. Use when asked how warm/cold/rainy it is right now."
            ),
            CatalogEntryTool(
                name: "getTrip",
                description: "The cities on the user's current trip, in itinerary order."
            ),
            CatalogEntryTool(name: "bookHotel", description: "Books a hotel room for given dates."),
            CatalogEntryTool(name: "lookupFlight", description: "Looks up a flight's status by number."),
            CatalogEntryTool(name: "convertTimezone", description: "Converts a time between timezones."),
        ]
    }

    @Test("an invented name spelling out a real tool's name resolves to that tool")
    func inventedGetWeatherForecastResolvesToGetWeather() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTools(Self.travelCatalog()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return tools.getWeatherForecast({ city: 'ATX' });")
        )

        #expect(output.contains("tools.getWeatherForecast \(Self.missingPathPhrase)"))
        #expect(output.contains("declare function getWeather("))
    }

    /// A guess that is a synonym and not a spelling mistake: `getItinerary`
    /// shares only the word `get` with each name of the catalog, and only the
    /// block of `getTrip` says "itinerary".
    @Test("an invented name resembling nothing still resolves by catalog relevance")
    func inventedGetItineraryResolvesToGetTrip() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTools(Self.travelCatalog()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return tools.getItinerary();"))

        #expect(output.contains("tools.getItinerary \(Self.missingPathPhrase)"))
        #expect(output.contains("tools.getTrip"))
    }

    @Test("a catalog-relevance hint names only its best match, not its runners-up")
    func catalogRelevanceHintNamesOnlyItsBestMatch() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTools(Self.travelCatalog()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return tools.getItinerary();"))

        // `getWeather` also ranks for `get itinerary`, after `getTrip`. It has
        // nothing to do with a trip: an order has no absolute floor, and a
        // second name hands a model that just guessed a function name one more
        // name to guess.
        #expect(!output.contains("tools.getWeather"))
    }

    @Test("with no discovery, the rest of a group is in docs() of the group")
    func theRestOfAGroupIsInDocsWithNoDiscovery() {
        #expect(
            UnknownToolHint.restLine(hiding: 2, inGroup: "files", hasDiscovery: false)
                == #"2 more; docs("files") gives the rest."#)
    }

    @Test("with no discovery and no group, the rest is in help()")
    func theRestIsInHelpWithNoDiscoveryAndNoGroup() {
        #expect(
            UnknownToolHint.restLine(hiding: 2, inGroup: nil, hasDiscovery: false)
                == "2 more; help() lists every tool.")
    }

    @Test("a list that shows each entry has no line of the rest")
    func aWholeListHasNoRestLine() {
        #expect(UnknownToolHint.restLine(hiding: 0, inGroup: "files", hasDiscovery: true) == nil)
    }

    /// The hint shows only the best match, and the cut is not silent: it
    /// says how many entries it does not show, and where they are.
    @Test("a catalog-relevance hint says where the runners-up are")
    func catalogRelevanceHintNamesTheRest() async throws {
        let resolution = try #require(await Self.resolve("getItinerary"))

        #expect(resolution.text.contains("more; searchTools gives the rest."), "text was: \(resolution.text)")
    }

    // MARK: - A snippet that named nothing real is steered to discovery

    /// The general answer names `searchTools`, and the closing line only says
    /// to repair the snippet, so the error names `searchTools` exactly one time
    /// (Multitool, snazafa).
    @Test("a snippet whose every tools.* path is unknown is sent to searchTools one time")
    func snippetNamingNothingRealIsSteeredToDiscovery() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return tools.sendEmail({ to: 'a@b.c' });")
        )

        #expect(output.contains("tools.sendEmail \(Self.missingPathPhrase)"))
        #expect(output.contains(UnknownToolHint.generalAnswer(hasDiscovery: true)))
        #expect(output.components(separatedBy: "searchTools").count - 1 == 1, "\(output)")
        #expect(output.contains(Self.repairClosing))
        #expect(!output.contains(Self.discoveryClosing))
    }

    @Test("a snippet that already reached a real tool keeps the repair-and-retry closing")
    func snippetThatReachedARealToolKeepsTheRepairClosing() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        // Same unknown path, same catalog, same `noMatch` tier as the test
        // above — the one difference is that this snippet also names
        // `tools.getCities`, which the catalog defines. A model holding a real
        // path has already discovered; it needs its snippet fixed, not a
        // search.
        let output = try await multiTool.call(
            arguments: RunCodeArguments(
                code: "const trip = await tools.getCities(); return tools.sendEmail(trip);"
            )
        )

        #expect(output.contains("tools.sendEmail \(Self.missingPathPhrase)"))
        #expect(output.contains(Self.repairClosing))
        #expect(!output.contains(Self.discoveryClosing))
    }

    @Test("a single-tool snippet written without any searchTools call still runs and returns its value")
    func singleToolSnippetWithoutPriorDiscoveryStillSucceeds() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return (await tools.getCities()).cities;")
        )

        #expect(output == "[\"AAA\",\"BBB\",\"CCC\"]")
        #expect(!output.contains(Self.discoveryClosing))
        #expect(!output.contains(Self.repairClosing))
    }

    // MARK: - Guard: a mis-called *existing* tool gets no did-you-mean noise

    @Test("a mis-called existing tool keeps its plain repairable error, with no does-not-exist hint")
    func misCalledExistingToolGetsNoHint() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(TempTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return tools.getTemperature({});"))

        #expect(!output.contains(Self.missingPathPhrase))
        #expect(output.contains(Self.repairClosing))
    }

    // MARK: - Imagined names reach the log

    /// Resolves `message` against `registry` the way `MultiTool` does, with
    /// no `runCode` round trip.
    ///
    /// `hint(message:surface:searcher:hasDiscovery:)` documents that its searcher
    /// must be indexing exactly `surface.entries`, which is the pairing
    /// `MultiTool.init` builds. Every direct call in this file comes through
    /// here, thus the pairing is spelled one time, and a test can name a tier
    /// directly rather than inferring it from rendered text.
    ///
    /// - Parameters:
    ///   - message: the thrown JS exception's message text.
    ///   - registry: the catalog to rank against.
    /// - Returns: the resolution, or nil when the message names no unknown
    ///   path.
    private static func hint(
        message: String, over registry: MultiTool.Registry
    ) async -> UnknownToolHint.Resolution? {
        await UnknownToolHint.hint(
            message: message,
            surface: registry.surface,
            searcher: MetadataSearcher(items: registry.surface.entries, mode: .retrieval),
            hasDiscovery: registry.supportsSearchTools
        )
    }

    /// Ranks `failedPath` against `travelCatalog()` the way `MultiTool` does.
    ///
    /// - Parameter failedPath: the invented dotted path to resolve.
    /// - Returns: the resolution, or nil when the message names no unknown
    ///   path.
    /// - Throws: whatever `MultiTool.Builder.buildRegistry()` throws.
    private static func resolve(_ failedPath: String) async throws -> UnknownToolHint.Resolution? {
        let registry = try MultiTool.Builder(mode: .open).addTools(travelCatalog()).buildRegistry()
        return await hint(
            message: "tools.\(failedPath) is not a function",
            over: registry
        )
    }

    @Test("a guess that is almost a real name is recorded with that name")
    func anAlmostRealNameIsRecordedInTheLogMessage() async throws {
        let resolution = try #require(await Self.resolve("getWeatherOutlook"))

        #expect(resolution.imaginedPath == "getWeatherOutlook")
        #expect(resolution.tier == .catalogRelevance)
        #expect(resolution.suggestedPaths == ["getWeather"])
        #expect(
            ImaginedToolLogRecord(metadata: resolution.logMetadata)
                == ImaginedToolLogRecord(imagined: "getWeatherOutlook", tier: "relevance", suggested: ["getWeather"])
        )
    }

    @Test("a guess that is a synonym is recorded with the entry that the search found")
    func relevanceTierIsRecordedInTheLogMessage() async throws {
        let resolution = try #require(await Self.resolve("getItinerary"))

        #expect(resolution.tier == .catalogRelevance)
        #expect(resolution.suggestedPaths == ["getTrip"])
        #expect(
            ImaginedToolLogRecord(metadata: resolution.logMetadata)
                == ImaginedToolLogRecord(imagined: "getItinerary", tier: "relevance", suggested: ["getTrip"])
        )
    }

    @Test("a guess no tier can answer is recorded as such, with an empty suggestion list")
    func unansweredGuessIsRecordedWithNoTierAndNoSuggestions() async throws {
        // `buildRegistry()` rejects an empty tool set, so the catalog that
        // answers nothing is a one-tool catalog the guess has nothing to do
        // with: `getCities` neither contains nor is contained by
        // `sendEmail`, and the retrieval tier ranks only entries some signal
        // genuinely matched.
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()

        let resolution = try #require(
            await Self.hint(
                message: "tools.sendEmail is not a function",
                over: registry
            )
        )

        #expect(resolution.tier == .noMatch)
        #expect(resolution.suggestedPaths.isEmpty)
        #expect(
            ImaginedToolLogRecord(metadata: resolution.logMetadata)
                == ImaginedToolLogRecord(imagined: "sendEmail", tier: "none", suggested: [])
        )
    }

    // MARK: - The general answer of a name that is no tool

    /// The answer of a snippet that calls `tools.<path>` on a one-tool catalog that has nothing
    /// near the path.
    ///
    /// - Parameters:
    ///   - path: the unknown path.
    ///   - registry: the catalog, with discovery or with no discovery.
    /// - Returns: the output of the run.
    /// - Throws: what the run throws.
    private static func output(calling path: String, on registry: MultiTool.Registry) async throws -> String {
        try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: "return tools.\(path)({});"))
    }

    @Test(
        "a name that nothing answers gets the general answer, which names searchTools and graphql",
        arguments: ["sendEmail", "rules.add", "marketplaces.list"])
    func nothingAnswersGivesTheGeneralAnswer(path: String) async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()

        let output = try await Self.output(calling: path, on: registry)

        // An old noun (`rules`, `marketplaces`) gets the same answer as each other name: no table.
        #expect(output.contains("tools.\(path) \(Self.missingPathPhrase). \(UnknownToolHint.generalAnswer(hasDiscovery: true))"))
        #expect(output.contains("searchTools"))
    }

    @Test("the general answer has the words that the owner decided")
    func theGeneralAnswerHasTheDecidedWords() {
        #expect(
            UnknownToolHint.generalAnswer(hasDiscovery: true)
                == "No tool of that name. Search the tools with searchTools, or use graphql.")
        #expect(UnknownToolHint.generalAnswer(hasDiscovery: false) == "No tool of that name. Use graphql.")
    }

    @Test("docs() of a dotted name under a tool that is no group gives the general answer")
    func docsOfAPathUnderAToolThatIsNoGroup() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()

        let output = try await MultiTool(registry: registry)
            .call(arguments: RunCodeArguments(code: #"return docs("getCities.foo");"#))
        let text = try RunOutput.decoded(String.self, from: output)

        #expect(text == "Unknown tool \"getCities.foo\". \(UnknownToolHint.generalAnswer(hasDiscovery: true))")
    }

    @Test("with no discovery, the general answer names graphql and no searchTools")
    func directModeGivesNoSearchTools() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry().directMode()

        let output = try await Self.output(calling: "rules.add", on: registry)

        #expect(output.contains(UnknownToolHint.generalAnswer(hasDiscovery: false)), "\(output)")
        #expect(!output.contains("searchTools"), "\(output)")
    }

    @Test("a near name keeps its did-you-mean, not the general answer")
    func nearNameKeepsTheSuggestion() async throws {
        let resolution = try #require(await Self.resolve("getWeatherOutlook"))

        #expect(resolution.suggestedPaths == ["getWeather"])
        #expect(!resolution.text.contains(UnknownToolHint.generalAnswer(hasDiscovery: true)))
    }

    @Test("docs() of a name that is no tool gives the general answer, with and with no discovery")
    func docsOfAnUnknownNameGivesTheGeneralAnswer() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()

        for (registry, hasDiscovery) in [(registry, true), (registry.directMode(), false)] {
            let output = try await MultiTool(registry: registry)
                .call(arguments: RunCodeArguments(code: #"return docs("rules.add");"#))
            let text = try RunOutput.decoded(String.self, from: output)

            #expect(text == "Unknown tool \"rules.add\". \(UnknownToolHint.generalAnswer(hasDiscovery: hasDiscovery))")
        }
    }

    @Test("docs() of a wrong spelling of a tool keeps its near names")
    func docsOfAWrongSpellingKeepsTheNearNames() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()

        let output = try await MultiTool(registry: registry)
            .call(arguments: RunCodeArguments(code: #"return docs("getCitys");"#))
        let text = try RunOutput.decoded(String.self, from: output)

        #expect(text.hasPrefix(#"Unknown tool "getCitys". Did you mean: getCities"#), "\(text)")
    }

    /// The guess the emission test drives.
    private static let emittedGuess = "getWeatherBulletin"

    @Test("an unknown tools.* path reaches the log at the notice level, exactly once")
    func unknownPathIsLoggedOnce() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTools(Self.travelCatalog()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let (records, labels) = try await TelemetryCapture.run(forbidding: []) { context in
            _ = try await multiTool.call(
                arguments: RunCodeArguments(code: "return tools.\(Self.emittedGuess)();")
            )
            let labels = LogReadback.records(.imaginedTool, in: context).map(\.label)
            return (ImaginedToolLogRecord.records(in: context), labels)
        }

        // The case binds no logger, thus the logger of the library writes the
        // record.
        #expect(labels == [LogReadback.libraryLoggerLabel])
        #expect(
            records == [
                ImaginedToolLogRecord(
                    imagined: Self.emittedGuess,
                    tier: "relevance",
                    suggested: ["getWeather"]
                )
            ]
        )
    }

    /// The control guess the non-emission test emits *after* the call it is
    /// asserting produced nothing — see that test for why it is there.
    private static let controlGuess = "getWeatherDigest"

    @Test("a mis-called existing tool reaches the log not at all")
    func misCalledExistingToolIsNotLogged() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTools(Self.travelCatalog())
            .addTool(TempTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let records = try await TelemetryCapture.run(forbidding: []) { context in
            // A real catalog path, called wrongly: the snippet takes the same
            // failure route the emitting test does, and the only difference
            // is that the path it names exists. The rendered text is checked
            // so this stays a mis-called *known* path rather than a snippet
            // that failed for some other reason.
            let misCall = try await multiTool.call(
                arguments: RunCodeArguments(code: "return tools.getTemperature({});")
            )
            #expect(misCall.contains("getTemperature"))
            #expect(!misCall.contains(Self.missingPathPhrase))
            // The control call keeps this test from passing vacuously if the
            // read-back ever stopped working: its record must be there.
            _ = try await multiTool.call(
                arguments: RunCodeArguments(code: "return tools.\(Self.controlGuess)();")
            )
            return ImaginedToolLogRecord.records(in: context)
        }

        #expect(records.map(\.imagined) == [Self.controlGuess])
    }

    // MARK: - A call on a group, not on one of its functions (^zhrjrax)

    /// The five-verb operation fixture, mounted standalone, so its verbs
    /// stand under `tools.notes` and `notes` is a group of the surface.
    ///
    /// - Returns: the registry.
    /// - Throws: whatever `MultiTool.Builder.buildRegistry()` throws.
    private static func notesRegistry() throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open).addTool(NotesOperationTool()).buildRegistry()
    }

    /// The uncaught form of the namespace call: no `try`, so the `TypeError`
    /// fails the whole run and the hint runs.
    private static let uncaughtNamespaceCall = "return await \(NotesOperationTool.namespaceCallSnippet);"

    /// A path that is neither an entry nor a group of the notes surface.
    private static let noGroupPath = "nothing"

    /// The greatest number of names a hint gives, written out here on
    /// purpose: one page of Extras `ListPaging.defaultSize`, which is 10. A
    /// test that read the limit off the code would hold whatever that
    /// constant said, which is the one thing this guard must not do.
    private static let groupVerbLimit = 10

    /// The group name of the catalog the limit test builds, which holds one
    /// verb more than the limit.
    private static let wideGroup = "wide"

    @Test("the exact TypeError of a call on tools.notes names every verb of the group as tools.notes.<verb>")
    func groupCallHintNamesEveryVerbOfTheGroup() async throws {
        let registry = try Self.notesRegistry()
        let group = try #require(registry.surface.entries.first?.group)
        let verbPaths = registry.surface.entries.map(\.path)

        let resolution = try #require(
            await Self.hint(
                message: NotesOperationTool.namespaceCallTypeErrorMessage,
                over: registry
            )
        )

        #expect(resolution.imaginedPath == group)
        #expect(resolution.suggestedPaths == verbPaths)
        #expect(verbPaths.allSatisfy { resolution.text.contains("tools.\($0)") }, "text was: \(resolution.text)")
        #expect(resolution.text.contains("tools.notes.add"))
        #expect(resolution.text.contains("tools.notes.tag"))
        // `tools.notes` exists, it is the group, so the hint must not say
        // that it does not.
        #expect(!resolution.text.contains(Self.missingPathPhrase), "text was: \(resolution.text)")
        #expect(resolution.directive == .repairSnippet)
        #expect(
            ImaginedToolLogRecord(metadata: resolution.logMetadata)
                == ImaginedToolLogRecord(imagined: group, tier: "group", suggested: verbPaths)
        )
    }

    @Test("an uncaught call on tools.notes fails the run, and the rendered error lists the verbs under JavaScriptCore's own text")
    func uncaughtGroupCallReachesTheHint() async throws {
        let registry = try Self.notesRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: Self.uncaughtNamespaceCall))

        #expect(output.contains(NotesOperationTool.namespaceCallTypeErrorMessage), "output was: \(output)")
        #expect(registry.surface.entries.allSatisfy { output.contains("tools.\($0.path)") }, "output was: \(output)")
        #expect(!output.contains(Self.missingPathPhrase), "output was: \(output)")
        #expect(output.contains(Self.repairClosing))
    }

    @Test("a call on a path that is no group keeps the does-not-exist hint the code gives today")
    func callOnNoGroupKeepsTheMissingPathHint() async throws {
        let registry = try Self.notesRegistry()

        let resolution = try #require(
            await Self.hint(
                message: "tools.\(Self.noGroupPath) is not a function. (In 'tools.\(Self.noGroupPath)({})', 'tools.\(Self.noGroupPath)' is undefined)",
                over: registry
            )
        )

        #expect(resolution.imaginedPath == Self.noGroupPath)
        #expect(resolution.text.hasPrefix("tools.\(Self.noGroupPath) \(Self.missingPathPhrase)"), "text was: \(resolution.text)")
        #expect(resolution.tier != .groupCall)
    }

    /// Makes a registry with one group of one verb more than a page.
    ///
    /// - Returns: The registry.
    /// - Throws: What the builder throws.
    private static func wideRegistry() throws -> MultiTool.Registry {
        let tools: [any Tool] = (1...(groupVerbLimit + 1)).map { number in
            CatalogEntryTool(name: "verb\(number)", description: "Verb \(number) of the wide group.")
        }
        return try MultiTool.Builder(mode: .open).addGroup(named: wideGroup, tools).buildRegistry()
    }

    @Test("a near-path hint names a page of ten close matches")
    func nearPathHintNamesAPageOfMatches() async throws {
        let missing = "\(Self.wideGroup).verb"

        let resolution = try #require(
            await Self.hint(message: "tools.\(missing) is not a function", over: try Self.wideRegistry()))

        #expect(resolution.suggestedPaths.count == Self.groupVerbLimit, "text was: \(resolution.text)")
    }

    @Test("a near-path hint that cuts its list says how many it does not show, and where they are")
    func nearPathHintNamesTheRest() async throws {
        let missing = "\(Self.wideGroup).verb"

        let resolution = try #require(
            await Self.hint(message: "tools.\(missing) is not a function", over: try Self.wideRegistry()))

        #expect(resolution.text.contains("1 more; searchTools gives the rest."), "text was: \(resolution.text)")
    }

    @Test("docs of an unknown name names a page of ten close matches")
    func docsOfAnUnknownNameNamesAPageOfMatches() async throws {
        let output = try await MultiTool(registry: try Self.wideRegistry())
            .call(arguments: RunCodeArguments(code: "return docs('\(Self.wideGroup).verbz');"))
        let text = try RunOutput.decoded(String.self, from: output)

        let names = try #require(text.firstMatch(of: /Did you mean: ([^?]*)\?/)).1.split(separator: ",")
        #expect(names.count == Self.groupVerbLimit, "text was: \(text)")
    }

    @Test("docs of an unknown name says how many close matches it does not show")
    func docsOfAnUnknownNameNamesTheRest() async throws {
        let output = try await MultiTool(registry: try Self.wideRegistry())
            .call(arguments: RunCodeArguments(code: "return docs('\(Self.wideGroup).verbz');"))
        let text = try RunOutput.decoded(String.self, from: output)

        #expect(text.hasSuffix("? 1 more; searchTools gives the rest."), "text was: \(text)")
    }

    @Test("a group-call hint names the first ten verbs at most, and says how many it does not show")
    func groupCallHintNamesAtMostAPageOfVerbs() async throws {
        let verbCount = Self.groupVerbLimit + 1
        let registry = try Self.wideRegistry()
        let verbPaths = registry.surface.entries.map(\.path)
        let hiddenPath = try #require(verbPaths.last)

        let resolution = try #require(
            await Self.hint(
                message: "tools.\(Self.wideGroup) is not a function",
                over: registry
            )
        )

        #expect(resolution.suggestedPaths == Array(verbPaths.prefix(Self.groupVerbLimit)))
        #expect(!resolution.text.contains("tools.\(hiddenPath)"), "text was: \(resolution.text)")
        #expect(resolution.text.contains("\(verbCount - Self.groupVerbLimit) more"), "text was: \(resolution.text)")

        // With no discovery, the closing line of the cut names docs(), not searchTools.
        let direct = try #require(
            await Self.hint(
                message: "tools.\(Self.wideGroup) is not a function",
                over: registry.directMode()
            )
        )
        #expect(!direct.text.contains("searchTools"), "text was: \(direct.text)")
        #expect(direct.text.contains(#"docs("\#(Self.wideGroup)")"#), "text was: \(direct.text)")
    }
}
