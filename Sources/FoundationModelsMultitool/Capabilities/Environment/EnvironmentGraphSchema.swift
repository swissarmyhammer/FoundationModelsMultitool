// The GraphQL schema of the `environment` endpoint: the arguments, the
// context, the resolver, the coded errors and the Graphiti API over one
// `EnvironmentContext`.
//
// The object types are the result types of the verbs (`NowResult`,
// `OperatingSystemResult`, `EnvironmentVariable`), with no copy. The schema
// shows each field of a result except `correction`: the endpoint gives a
// coded error in place of a correction.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - Arguments

/// The arguments of `Query.now`.
struct EnvironmentGraphNowArguments: Codable, Sendable {
    /// The IANA identifier of a time zone, or `nil` for the time zone of the
    /// session.
    let timeZone: String?
}

/// The arguments of `Query.variables`.
struct EnvironmentGraphVariablesArguments: Codable, Sendable {
    /// The exact name of the one variable to give, or `nil`.
    let name: String?

    /// The start of each name to give, or `nil`.
    let prefix: String?
}

// MARK: - Numbers larger than an Int

extension NowResult {
    /// ``epochSeconds`` as a `Float` of GraphQL. The GraphQL `Int` holds at
    /// most 2^31 - 1, and the seconds since 1970 pass that value in 2038.
    var epochSecondCount: Double {
        Double(epochSeconds)
    }
}

extension OperatingSystemResult {
    /// ``physicalMemoryBytes`` as a `Float` of GraphQL. The GraphQL `Int`
    /// holds at most 2^31 - 1 (2 GiB less one byte), and the memory of a
    /// host is larger.
    var physicalMemoryByteCount: Double {
        Double(physicalMemoryBytes)
    }
}

// MARK: - Errors

/// The coded errors of the `environment` endpoint: one for each correction of
/// a verb that is a mistake of the call, with an `UPPER_SNAKE` code in
/// `extensions.code`. Each message is the text of the correction of the verb.
enum EnvironmentGraphError: CodedError, Equatable {
    /// `UNKNOWN_TIME_ZONE`: the identifier names no time zone.
    case unknownTimeZone(identifier: String)

    /// `NAME_AND_PREFIX`: the call gave `name` and `prefix` together.
    case nameAndPrefix

    /// The code of the error, for example `UNKNOWN_TIME_ZONE`.
    var code: String {
        switch self {
        case .unknownTimeZone: "UNKNOWN_TIME_ZONE"
        case .nameAndPrefix: "NAME_AND_PREFIX"
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .unknownTimeZone(let identifier):
            Now.unknownTimeZoneCorrection(for: identifier)
        case .nameAndPrefix:
            Variables.nameAndPrefixCorrection
        }
    }
}

// MARK: - Resolver and context

/// The context of one call of the `environment` endpoint.
struct EnvironmentGraphContext: GraphQLRunContext {
    /// The warnings of the call.
    let warnings = ResponseWarnings()
}

/// The root resolver of the `environment` endpoint. Each field calls the verb
/// of `tools.environment` with the same name over the one context.
struct EnvironmentGraphResolver: Sendable {
    /// The inputs that each verb reads.
    let environment: EnvironmentContext

    /// Resolves `Query.now` through the `now` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The time zone, or none.
    /// - Returns: The date and the time now.
    /// - Throws: `UNKNOWN_TIME_ZONE` when the identifier names no time zone.
    func now(context _: EnvironmentGraphContext, arguments: EnvironmentGraphNowArguments) async throws -> NowResult {
        let result = try await Now(context: environment).call(arguments: NowArguments(timeZone: arguments.timeZone))
        // The verb gives a correction for one mistake only: an identifier
        // that names no time zone.
        if let identifier = arguments.timeZone, result.correction != nil {
            throw EnvironmentGraphError.unknownTimeZone(identifier: identifier)
        }
        return result
    }

    /// Resolves `Query.os` through the `os` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The facts of the operating system and of the host.
    /// - Throws: Nothing in practice; the verb does not throw.
    func os(context _: EnvironmentGraphContext, arguments _: NoArguments) async throws -> OperatingSystemResult {
        try await OperatingSystem(context: environment).call(arguments: OperatingSystemArguments())
    }

    /// Resolves `Query.workingDirectory` and `Query.cwd`: the working directory of the session.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The absolute path of the working directory.
    func workingDirectory(context _: EnvironmentGraphContext, arguments _: NoArguments) -> String {
        environment.workingDirectory()
    }

    /// Resolves `Query.variables` through the `variables` verb: the same
    /// filter, and each value as the process has it.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: One exact name, or one prefix, or neither.
    /// - Returns: The variables that the arguments select, in name order. A
    ///   name that is not set gives an empty list.
    /// - Throws: `NAME_AND_PREFIX` when the call gives `name` and `prefix`
    ///   together.
    func variables(
        context _: EnvironmentGraphContext, arguments: EnvironmentGraphVariablesArguments
    ) async throws -> [EnvironmentVariable] {
        let verbArguments = VariablesArguments(name: arguments.name, prefix: arguments.prefix)
        guard !Variables.asksForNameAndPrefix(verbArguments) else {
            throw EnvironmentGraphError.nameAndPrefix
        }
        // For a name that is not set, the verb gives a correction and no
        // variable: the endpoint gives that empty list.
        return try await Variables(context: environment).call(arguments: verbArguments).variables
    }
}

// MARK: - The API

/// The Graphiti engine of the `environment` endpoint.
struct EnvironmentGraphAPI: API {
    /// One type of the schema of the endpoint.
    typealias SchemaType = TypeComponent<EnvironmentGraphResolver, EnvironmentGraphContext>

    /// The schema of the endpoint, built once. It does not depend on a
    /// context: the resolver that a call gives holds the context.
    static let builtSchema = Result { try makeSchema() }

    /// The root resolver.
    let resolver: EnvironmentGraphResolver

    /// The schema.
    let schema: Schema<EnvironmentGraphResolver, EnvironmentGraphContext>

    /// Builds the schema of the endpoint.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<EnvironmentGraphResolver, EnvironmentGraphContext> {
        try SchemaBuilder(EnvironmentGraphResolver.self, EnvironmentGraphContext.self)
            .add {
                nowType()
                operatingSystemType()
                Type(EnvironmentVariable.self, as: "Variable") {
                    Field("name", at: \.name).description("The name of the variable.")
                    Field("value", at: \.value)
                        .description("The value of the variable, as the process has it. It can be empty.")
                }
                .description("One environment variable: its name and its value.")
            }
            .addQuery {
                Field("now", at: EnvironmentGraphResolver.now) {
                    Argument("timeZone", at: \.timeZone)
                        .description(
                            "An IANA time zone identifier, for example Europe/Paris. Null to use the time zone of "
                                + "the session.")
                }
                .description(
                    "The current date and the current time. An unknown time zone gives UNKNOWN_TIME_ZONE.")
                Field("os", at: EnvironmentGraphResolver.os)
                    .description("The facts of the operating system and of the host.")
                Field("workingDirectory", at: EnvironmentGraphResolver.workingDirectory)
                    .description(
                        "The absolute path of the working directory of the session: the folder that a relative "
                            + "path and a shell command start from.")
                Field("cwd", at: EnvironmentGraphResolver.workingDirectory)
                    .description("The same as workingDirectory: the absolute path of the working directory.")
                Field("variables", at: EnvironmentGraphResolver.variables) {
                    Argument("name", at: \.name)
                        .description(
                            "The exact name of the one variable to give, with the same case (PATH, not path). A "
                                + "name that is not set gives an empty list. Do not give it together with prefix.")
                    Argument("prefix", at: \.prefix)
                        .description(
                            "Give each variable whose name starts with this text, with the same case. Do not give "
                                + "it together with name.")
                }
                .description(
                    "The environment variables of the process in name order, each value as the process has it. "
                        + "With no argument, each variable. name and prefix together give NAME_AND_PREFIX.")
            }
            .build()
    }

    /// The `Now` object type.
    ///
    /// - Returns: The type.
    private static func nowType() -> SchemaType {
        Type(NowResult.self, as: "Now") {
            Field("iso8601", at: \.iso8601)
                .description("The local time with its offset, for example 2026-10-08T14:03:27-07:00.")
            Field("utc", at: \.utc).description("The same instant in UTC, for example 2026-10-08T21:03:27Z.")
            Field("date", at: \.date).description("The local date, as yyyy-MM-dd.")
            Field("time", at: \.time).description("The local time of the day, as HH:mm:ss on a 24-hour clock.")
            Field("weekday", at: \.weekday)
                .description("The English name of the local day of the week, for example Thursday.")
            Field("timeZone", at: \.timeZone)
                .description("The identifier of the time zone, for example America/Los_Angeles.")
            Field("utcOffset", at: \.utcOffset).description("The offset from UTC at this instant, for example -07:00.")
            Field("epochSeconds", at: \.epochSecondCount)
                .description(
                    "The whole seconds since 1970-01-01T00:00:00Z. A Float, because the count passes the largest "
                        + "Int in 2038.")
        }
        .description("The date and the time now, in one time zone.")
    }

    /// The `OperatingSystem` object type.
    ///
    /// - Returns: The type.
    private static func operatingSystemType() -> SchemaType {
        Type(OperatingSystemResult.self, as: "OperatingSystem") {
            Field("name", at: \.name).description("The name of the platform, for example macOS.")
            Field("version", at: \.version)
                .description("The version of the operating system, as major.minor.patch, for example 27.0.1.")
            Field("build", at: \.build).description("The text of the version and of the build, as the system gives it.")
            Field("architecture", at: \.architecture)
                .description("The processor architecture, for example arm64 or x86_64.")
            Field("hostName", at: \.hostName)
                .description("The name of the host. It is empty when the system cannot give it.")
            Field("userName", at: \.userName).description("The login name of the user that runs the process.")
            Field("homeDirectory", at: \.homeDirectory)
                .description("The absolute path of the home folder of the user.")
            Field("processorCount", at: \.processorCount)
                .description("The number of the processors that the system can use now.")
            Field("physicalMemoryBytes", at: \.physicalMemoryByteCount)
                .description(
                    "The size of the physical memory, in bytes. A Float, because the size can be larger than the "
                        + "largest Int; each size up to 2^53 is exact.")
            Field("locale", at: \.locale).description("The identifier of the current locale, for example en_US.")
        }
        .description("The facts of the operating system and of the host.")
    }
}
