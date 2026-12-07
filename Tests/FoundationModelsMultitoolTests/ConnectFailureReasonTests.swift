import Foundation
import MCP
import MCPTestServer
import System
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the typed reason of a connect whose attempts all failed:
/// `MCPServerError.backoffExhausted` gives the cause as a
/// `ConnectFailureReason`, so that a host reads no text to know it, and
/// `lastError` keeps the text for a person.
@Suite("ConnectFailureReason")
struct ConnectFailureReasonTests {
    /// The name of each server of this suite.
    private static let serverName = "failure-reason-server"

    /// A policy of one attempt. Its times are arbitrary: no clock of this
    /// suite waits for a real time.
    private static let oneAttempt = BackoffPolicy(maxAttempts: 1)

    /// An error that is no error of a transport, of a process or of the MCP
    /// protocol.
    private struct UnknownFailure: Error {}

    /// One error of the last attempt, and the reason that it must give.
    struct ReasonCase: Sendable, CustomTestStringConvertible {
        /// The error of the attempt.
        let error: any Error

        /// The reason that the host must get.
        let reason: ConnectFailureReason

        /// The name of the case in the test report.
        var testDescription: String { "\(error) gives \(reason)" }
    }

    /// The JSON-RPC code of the error that the scripted server gives.
    private static let serverErrorCode = -32050

    /// The errors that a transport, a process and the MCP client give, with
    /// their reasons.
    static let reasonCases = [
        ReasonCase(error: MCPServerError.connectAttemptTimedOut, reason: .timedOut),
        ReasonCase(error: URLError(.timedOut), reason: .timedOut),
        ReasonCase(error: MCPError.transportError(Errno.timedOut), reason: .timedOut),
        ReasonCase(
            error: StdioServerProcess.StdioServerProcessError.spawnFailed(command: "/bin/cat", errno: EMFILE),
            reason: .processNotStarted),
        ReasonCase(error: MCPError.connectionClosed, reason: .connectionEnded),
        ReasonCase(error: MCPError.transportError(Errno.brokenPipe), reason: .connectionEnded),
        ReasonCase(error: MCPError.transportError(Errno.socketNotConnected), reason: .connectionEnded),
        ReasonCase(error: URLError(.networkConnectionLost), reason: .connectionEnded),
        ReasonCase(error: Errno.connectionRefused, reason: .connectionRefused),
        ReasonCase(error: URLError(.cannotConnectToHost), reason: .connectionRefused),
        ReasonCase(
            error: MCPError.serverError(code: serverErrorCode, message: "no"),
            reason: .protocolError(code: serverErrorCode)),
        ReasonCase(
            error: MCPError.methodNotFound("initialize"),
            reason: .protocolError(code: MCPError.methodNotFound(nil).code)),
        ReasonCase(error: MCPError.transportError(UnknownFailure()), reason: .other),
        ReasonCase(error: UnknownFailure(), reason: .other),
    ]

    @Test("each cause of the last attempt gives its typed reason, and the text stays the same", arguments: reasonCases)
    func eachCauseGivesItsReason(_ reasonCase: ReasonCase) async {
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        await #expect(
            throws: MCPServerError.backoffExhausted(
                serverName: Self.serverName, attempts: Self.oneAttempt.maxAttempts,
                lastError: String(describing: reasonCase.error),
                stdioError: reasonCase.error as? StdioServerProcess.StdioServerProcessError,
                reason: reasonCase.reason)
        ) {
            try await server.connect(via: { throw reasonCase.error }, backoffPolicy: Self.oneAttempt)
        }
    }

    /// The transport never connects, and the test opens the clock of the
    /// timeout. Thus only the timeout can end the attempt.
    @Test("an attempt that passes its time limit gives the reason timedOut")
    func aTimedOutAttemptGivesTimedOut() async {
        let attemptClock = GatedClock()
        attemptClock.open()
        let server = MCPTestSupport.makeServer(name: Self.serverName, connectAttemptClock: attemptClock)

        await #expect(
            throws: MCPServerError.backoffExhausted(
                serverName: Self.serverName, attempts: Self.oneAttempt.maxAttempts,
                lastError: "connectAttemptTimedOut", stdioError: nil, reason: .timedOut)
        ) {
            try await server.connect(via: HangingTransport(), backoffPolicy: Self.oneAttempt)
        }
    }

    /// The codes of an error answer that a live server can give. The decoder of
    /// the SDK makes `.connectionClosed` from the first one and
    /// `.transportError` from the second one.
    static let answeredCodes = [-32000, -32001, -32603, serverErrorCode]

    /// The error that the decoder of the SDK makes from an error answer.
    ///
    /// - Parameter code: The code of the answer.
    /// - Returns: The error.
    /// - Throws: A decoding error.
    private static func decodedError(code: Int) throws -> MCPError {
        let wire = #"{"code":\#(code),"message":"\#(AnsweringTransport.errorMessage)"}"#
        return try JSONDecoder().decode(MCPError.self, from: Data(wire.utf8))
    }

    @Test("an error answer of a live server gives the reason protocolError with its code", arguments: answeredCodes)
    func anErrorAnswerGivesProtocolError(_ code: Int) async throws {
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let lastError = String(describing: try Self.decodedError(code: code))

        await #expect(
            throws: MCPServerError.backoffExhausted(
                serverName: Self.serverName, attempts: Self.oneAttempt.maxAttempts, lastError: lastError,
                stdioError: nil, reason: .protocolError(code: code))
        ) {
            try await server.connect(
                via: AnsweringTransport(answer: .error(code: code)), backoffPolicy: Self.oneAttempt)
        }
    }

    @Test("a connect with no policy throws the error of the SDK for an error answer", arguments: answeredCodes)
    func aSingleConnectThrowsTheRawError(_ code: Int) async throws {
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let expected = String(describing: try Self.decodedError(code: code))

        let thrown = await #expect(throws: MCPError.self) {
            try await server.connect(via: AnsweringTransport(answer: .error(code: code)))
        }

        #expect(thrown.map { String(describing: $0) } == expected)
    }

    @Test("the end of the connection before the answer gives the reason connectionEnded")
    func aDropGivesConnectionEnded() async {
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        await #expect(
            throws: MCPServerError.backoffExhausted(
                serverName: Self.serverName, attempts: Self.oneAttempt.maxAttempts,
                lastError: String(describing: MCPError.connectionClosed), stdioError: nil, reason: .connectionEnded)
        ) {
            try await server.connect(via: AnsweringTransport(answer: .drop), backoffPolicy: Self.oneAttempt)
        }
    }

    /// The decoder of the SDK reads an array of answers too. The code -32000 is
    /// the code that the decoder makes `.connectionClosed` from.
    @Test("an error answer in a batch gives the reason protocolError with its code", arguments: answeredCodes)
    func aBatchedErrorAnswerGivesProtocolError(_ code: Int) async throws {
        let server = MCPTestSupport.makeServer(name: Self.serverName)
        let lastError = String(describing: try Self.decodedError(code: code))

        await #expect(
            throws: MCPServerError.backoffExhausted(
                serverName: Self.serverName, attempts: Self.oneAttempt.maxAttempts, lastError: lastError,
                stdioError: nil, reason: .protocolError(code: code))
        ) {
            try await server.connect(
                via: AnsweringTransport(answer: .batchedError(code: code)), backoffPolicy: Self.oneAttempt)
        }
    }

    /// The server answers `initialize`, then refuses a notification with an
    /// error that has no id, and then ends before it answers `tools/list`. The
    /// refusal belongs to no request, thus the end is the cause.
    @Test("an error answer to a notification does not hide the end of the connection")
    func anErrorForANotificationDoesNotHideADrop() async {
        let server = MCPTestSupport.makeServer(name: Self.serverName)

        await #expect(
            throws: MCPServerError.backoffExhausted(
                serverName: Self.serverName, attempts: Self.oneAttempt.maxAttempts,
                lastError: String(describing: MCPError.connectionClosed), stdioError: nil, reason: .connectionEnded)
        ) {
            try await server.connect(
                via: AnsweringTransport(
                    answer: .dropAfterInitialize(notificationErrorCode: MCPError.methodNotFound(nil).code)),
                backoffPolicy: Self.oneAttempt)
        }
    }
}
