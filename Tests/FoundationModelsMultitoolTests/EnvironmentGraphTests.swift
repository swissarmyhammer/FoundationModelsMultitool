// `EnvironmentGraphTests` — the behavioral suite of the `environment` GraphQL
// endpoint (task `^gn6mxr2`).
//
// Each test makes the endpoint over an `EnvironmentContext` that it fills: a
// fixed clock, a fixed time zone, fixed facts of the host, and fixed
// variables. No test reads the real process, the real clock, or the real
// time zone, thus each value is the same on each machine.

import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for ``EnvironmentGraph``: the three queries, their coded
/// errors, the descriptions, and the golden file of the schema.
@Suite("EnvironmentGraphTests")
struct EnvironmentGraphTests {

    // MARK: - Fixtures

    /// The injected instant: 2026-10-08T21:03:27Z, a Thursday.
    private static let instant = Date(timeIntervalSince1970: 1_791_493_407)

    /// The injected time zone of the session.
    private static let losAngeles = "America/Los_Angeles"

    /// A time zone that a call can give as an argument. At ``instant`` it is
    /// on a different date from Los Angeles.
    private static let tokyo = "Asia/Tokyo"

    /// An identifier that names no time zone.
    private static let unknownZone = "Not/AZone"

    /// A size of the physical memory that is larger than the largest GraphQL
    /// `Int` (2^31 - 1): 64 GiB.
    private static let largeMemoryBytes = 68_719_476_736

    /// The injected facts of the host.
    private static let host = OperatingSystemResult(
        name: "TestOS",
        version: "9.8.7",
        build: "Version 9.8.7 (Build 1A2b3)",
        architecture: "test64",
        hostName: "test-host.example",
        userName: "tester",
        homeDirectory: "/Users/tester",
        processorCount: 6,
        physicalMemoryBytes: largeMemoryBytes,
        locale: "de_CH")

    /// The injected variables. One value holds a secret, because the endpoint
    /// gives each value as the process has it, the same as the tool verb.
    private static let injected = [
        "PATH": "/usr/bin:/bin",
        "APP_MODE": "debug mode",
        "APP_TOKEN": "s3cr3t",
        "APP_EMPTY": "",
    ]

    /// The prefix that three of the injected names start with.
    private static let appPrefix = "APP_"

    /// A name that no injected variable has.
    private static let unsetName = "NOT_SET_ANYWHERE"

    /// The selection of each field of `now`.
    private static let nowSelection = "{ iso8601 utc date time weekday timeZone utcOffset epochSeconds }"

    /// The selection of each field of `os`.
    private static let osSelection =
        "{ name version build architecture hostName userName homeDirectory processorCount physicalMemoryBytes locale }"

    /// The name of the golden file of the schema, under
    /// `Tests/FoundationModelsMultitoolTests/Goldens`.
    private static let goldenFileName = "environment.graphql"

    /// The endpoint over the injected inputs.
    ///
    /// - Parameter variables: Gives the variables at each call. The default
    ///   gives ``injected``.
    /// - Returns: The endpoint.
    private static func makeGraph(
        variables: @escaping @Sendable () -> [String: String] = { injected }
    ) throws -> EnvironmentGraph {
        let zone = try #require(TimeZone(identifier: losAngeles))
        return EnvironmentGraph(
            context: EnvironmentContext(
                variables: variables, operatingSystem: { host }, now: { instant }, timeZone: zone,
                workingDirectory: { workingDirectory }))
    }

    /// The injected working directory of the session.
    private static let workingDirectory = "/work/project"

    /// The name and the value of each variable of a `variables` reply.
    ///
    /// - Parameter reply: The reply.
    /// - Returns: Each pair, in the order of the reply.
    /// - Throws: An error when the reply has no `variables` list.
    private static func pairs(of reply: GraphQLReply) throws -> [[String]] {
        try reply.list("variables").map { variable in
            [variable["name"] as? String ?? "", variable["value"] as? String ?? ""]
        }
    }

    // MARK: - The endpoint contract

    /// The endpoint is `environment`, version 1, with the server scope.
    @Test("the endpoint is environment, version 1, with the server scope")
    func theEndpointFacts() throws {
        let graph = try Self.makeGraph()

        #expect([graph.name, graph.version] == ["environment", "1"])
        #expect(graph.scope == .server)
    }

    /// Each type, field and argument of the schema has a description,
    /// because a client learns the schema with introspection.
    @Test("each part of the schema has a description")
    func eachPartOfTheSchemaHasADescription() throws {
        let undescribed = try GraphQLSchemaDescriptions.undescribed(in: buildSchema(source: Self.makeGraph().schema))

        #expect(undescribed.isEmpty, "undescribed: \(undescribed)")
    }

    /// The SDL schema is the schema in the golden file.
    @Test("the schema matches the golden file")
    func theSchemaMatchesTheGoldenFile() throws {
        let goldenFile = RepositoryFile.root
            .appendingPathComponent("Tests/FoundationModelsMultitoolTests/Goldens")
            .appendingPathComponent(Self.goldenFileName)

        let problems = GraphQLSchemaGolden.problems(of: try Self.makeGraph().schema, against: goldenFile)

        #expect(problems.isEmpty, "problems: \(problems)")
    }

    // MARK: - now

    /// With no argument, `now` gives each field in the time zone of the
    /// session, as the `now` verb does.
    @Test("now with no argument gives each field in the time zone of the session")
    func nowGivesEachFieldInTheTimeZoneOfTheSession() async throws {
        let reply = try await GraphQLReply.run("{ now \(Self.nowSelection) }", on: Self.makeGraph())

        let now = try reply.object("now")
        #expect(
            now as NSDictionary
                == [
                    "iso8601": "2026-10-08T14:03:27-07:00", "utc": "2026-10-08T21:03:27Z", "date": "2026-10-08",
                    "time": "14:03:27", "weekday": "Thursday", "timeZone": Self.losAngeles, "utcOffset": "-07:00",
                    "epochSeconds": 1_791_493_407,
                ])
    }

    /// A `timeZone` argument changes each local field.
    @Test("now with timeZone Asia/Tokyo gives the date in Tokyo")
    func nowWithATimeZoneGivesTheDateInThatTimeZone() async throws {
        let reply = try await GraphQLReply.run(
            "{ now(timeZone: \"\(Self.tokyo)\") { date timeZone } }", on: Self.makeGraph())

        #expect(try reply.object("now") as NSDictionary == ["date": "2026-10-09", "timeZone": Self.tokyo])
    }

    /// An identifier that names no time zone gives `UNKNOWN_TIME_ZONE`.
    @Test("now with an unknown time zone gives UNKNOWN_TIME_ZONE")
    func nowWithAnUnknownTimeZoneGivesTheCodedError() async throws {
        let reply = try await GraphQLReply.run(
            "{ now(timeZone: \"\(Self.unknownZone)\") { date } }", on: Self.makeGraph())

        #expect(reply.codes == ["UNKNOWN_TIME_ZONE"])
    }

    // MARK: - workingDirectory

    /// `workingDirectory` and its short name `cwd` give the working directory of the session.
    @Test("workingDirectory and cwd give the working directory of the session")
    func workingDirectoryAndCwdGiveTheWorkingDirectory() async throws {
        let reply = try await GraphQLReply.run("{ workingDirectory cwd }", on: Self.makeGraph())

        #expect(reply.data?["workingDirectory"] as? String == Self.workingDirectory)
        #expect(reply.data?["cwd"] as? String == Self.workingDirectory)
    }

    /// The default working directory is the one of the tool context of the call.
    @Test("the default working directory is the working directory of the tool context")
    func defaultWorkingDirectoryIsTheOneOfTheToolContext() throws {
        let folder = URL(fileURLWithPath: "/tmp/session-folder", isDirectory: true)
        let session = LeasedSession(workingDirectory: folder)

        let read = ToolContext.$current.withValue(session.context) { EnvironmentContext().workingDirectory() }

        #expect(read == folder.path)
    }

    // MARK: - os

    /// `os` gives each fact of the host, and a memory size larger than the
    /// largest GraphQL `Int`.
    @Test("os gives each fact of the host")
    func osGivesEachFactOfTheHost() async throws {
        let reply = try await GraphQLReply.run("{ os \(Self.osSelection) }", on: Self.makeGraph())

        #expect(
            try reply.object("os") as NSDictionary
                == [
                    "name": "TestOS", "version": "9.8.7", "build": "Version 9.8.7 (Build 1A2b3)",
                    "architecture": "test64", "hostName": "test-host.example", "userName": "tester",
                    "homeDirectory": "/Users/tester", "processorCount": 6,
                    "physicalMemoryBytes": Self.largeMemoryBytes, "locale": "de_CH",
                ])
    }

    // MARK: - variables

    /// With no argument, `variables` gives each variable in name order, and
    /// each value as the process has it.
    @Test("variables with no argument gives each variable in name order")
    func variablesGivesEachVariableInNameOrder() async throws {
        let reply = try await GraphQLReply.run("{ variables { name value } }", on: Self.makeGraph())

        #expect(
            try Self.pairs(of: reply) == [
                ["APP_EMPTY", ""], ["APP_MODE", "debug mode"], ["APP_TOKEN", "s3cr3t"], ["PATH", "/usr/bin:/bin"],
            ])
    }

    /// `name` gives only the variable with that exact name.
    @Test("variables with name gives the one variable")
    func variablesWithANameGivesTheOneVariable() async throws {
        let reply = try await GraphQLReply.run("{ variables(name: \"PATH\") { name value } }", on: Self.makeGraph())

        #expect(try Self.pairs(of: reply) == [["PATH", "/usr/bin:/bin"]])
    }

    /// `name` matches with the same case, as the verb does.
    @Test("variables with name path in lower case gives no variable")
    func variablesWithANameMatchesTheCase() async throws {
        let reply = try await GraphQLReply.run("{ variables(name: \"path\") { name } }", on: Self.makeGraph())

        #expect(try reply.list("variables").isEmpty)
    }

    /// A name that is not set gives an empty list and no error.
    @Test("variables with a name that is not set gives an empty list and no error")
    func variablesWithAnUnsetNameGivesAnEmptyList() async throws {
        let reply = try await GraphQLReply.run(
            "{ variables(name: \"\(Self.unsetName)\") { name } }", on: Self.makeGraph())

        let variables = try reply.list("variables")
        #expect(reply.codes.isEmpty && variables.isEmpty)
    }

    /// `prefix` gives each variable whose name starts with it, in name order.
    @Test("variables with prefix gives each variable whose name starts with it")
    func variablesWithAPrefixGivesEachMatch() async throws {
        let reply = try await GraphQLReply.run(
            "{ variables(prefix: \"\(Self.appPrefix)\") { name } }", on: Self.makeGraph())

        #expect(try reply.list("variables").map { $0["name"] as? String } == ["APP_EMPTY", "APP_MODE", "APP_TOKEN"])
    }

    /// `name` and `prefix` together give `NAME_AND_PREFIX`.
    @Test("variables with name and prefix gives NAME_AND_PREFIX")
    func variablesWithANameAndAPrefixGivesTheCodedError() async throws {
        let reply = try await GraphQLReply.run(
            "{ variables(name: \"PATH\", prefix: \"P\") { name } }", on: Self.makeGraph())

        #expect(reply.codes == ["NAME_AND_PREFIX"])
    }

    /// Each call reads the variables again, thus a change between two calls
    /// shows in the second reply.
    @Test("variables reads the variables at each call")
    func variablesReadsTheVariablesAtEachCall() async throws {
        let live = Mutex(["FIRST": "1"])
        let graph = try Self.makeGraph(variables: { live.withLock { $0 } })
        _ = try await GraphQLReply.run("{ variables { name } }", on: graph)
        live.withLock { $0 = ["SECOND": "2"] }

        let reply = try await GraphQLReply.run("{ variables { name } }", on: graph)

        #expect(try reply.list("variables").map { $0["name"] as? String } == ["SECOND"])
    }
}
