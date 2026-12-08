// `SessionsToolShareTests` — the share of a session as a noun of the
// `sessions` tool (D208 (k), TestudoApp D250): `show share`, `add share`,
// `edit share` and `remove share`, and the host protocol `SessionSharer`.
//
// Each case uses its own `InMemorySessionDirectory` and its own fake sharer
// from the fixtures. Each case reads the calls of the fake after the call of
// the tool, so it proves what the tool asked the sharer to do, and not only
// the text of the answer. No case waits for a time.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Behavioral tests for the share operations of ``SessionsTool``.
@Suite("SessionsToolShareTests", .ownsTemporaryDirectories)
struct SessionsToolShareTests {

    // MARK: - Constants

    /// The shared fixtures of the `sessions` tool tests.
    private typealias Fixtures = SessionsToolFixtures

    /// The op string of `show share`.
    private static let showOp = "show share"

    /// The op string of `add share`.
    private static let shareOp = "add share"

    /// The op string of `edit share`.
    private static let updateOp = "edit share"

    /// The op string of `remove share`.
    private static let stopOp = "remove share"

    /// The title of the session that the reference cases name.
    private static let otherTitle = "Parser review"

    /// The words of the corrective of a session with no share.
    private static let notSharedWords = "has no share"

    /// The text of the failure of the failing sharer.
    private static let failureText = "the iCloud account is signed out"

    /// The options of a share that has all three options that a call can
    /// give different from the defaults of `add share`.
    private static let otherOptions = SessionShareOptions(
        includeThoughts: false, includeToolOutput: false, anyoneWithLink: false)

    /// The fields of `add share` and `edit share` that ask for ``otherOptions``.
    private static var otherOptionFields: [(String, any ConvertibleToGeneratedContent)] {
        [("thoughts", false), ("toolOutput", false), ("anyoneWithLink", false)]
    }

    // MARK: - Helpers

    /// Calls one operation as the caller.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - fields: The fields of the operation.
    ///   - sharer: The sharer of the tool, or `nil` for none.
    ///   - directory: The directory of the tool.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    private static func callAsCaller(
        _ op: String,
        _ fields: [(String, any ConvertibleToGeneratedContent)] = [],
        sharer: (any SessionSharer)?,
        in directory: InMemorySessionDirectory = InMemorySessionDirectory()
    ) async throws -> String {
        let tool = try SessionsTool(directory: directory, sharer: sharer)
        return try await Fixtures.asCaller(in: directory) { _ in
            try await tool.call(arguments: Fixtures.payload(op, fields))
        }
    }

    /// Calls one operation as the caller, after the caller session got a
    /// share with `options`.
    ///
    /// - Parameters:
    ///   - op: The op string.
    ///   - fields: The fields of the operation.
    ///   - options: The options of the existing share of the caller.
    ///   - sharer: The sharer of the tool, with no share at the start.
    /// - Returns: The caller id and the answer of the tool.
    /// - Throws: What the tool throws.
    private static func callAsSharedCaller(
        _ op: String,
        _ fields: [(String, any ConvertibleToGeneratedContent)] = [],
        options: SessionShareOptions = .defaults,
        sharer: RecordingSessionSharer
    ) async throws -> (callerID: ULID, output: String) {
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory, sharer: sharer)
        return try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await sharer.share(callerID, options: options)
            return (callerID, try await tool.call(arguments: Fixtures.payload(op, fields)))
        }
    }

    // MARK: - add share

    @Test("add share with no id shares the caller session")
    func shareWithNoIDSharesTheCaller() async throws {
        let directory = InMemorySessionDirectory()
        let sharer = RecordingSessionSharer()
        let tool = try SessionsTool(directory: directory, sharer: sharer)

        let callerID = try await Fixtures.asCaller(in: directory) { callerID in
            _ = try await tool.call(arguments: Fixtures.payload(Self.shareOp))
            return callerID
        }

        #expect(await sharer.calls == [.share(callerID, .defaults)])
    }

    @Test("the defaults of add share: the thoughts, the tool output, anyone with the link, and kept updated")
    func theDefaultsOfAddShare() {
        #expect(
            SessionShareOptions.defaults
                == SessionShareOptions(
                    includeThoughts: true, includeToolOutput: true, anyoneWithLink: true, keepUpdated: true))
    }

    @Test("add share with each option gives the options to the sharer")
    func shareWithEachOptionGivesTheOptions() async throws {
        let sharer = RecordingSessionSharer()

        _ = try await Self.callAsCaller(
            Self.shareOp,
            Self.otherOptionFields,
            sharer: sharer)

        #expect(await sharer.calls.map(\.options) == [Self.otherOptions])
    }

    @Test("add share with the id, @<short id> or @<slug> shares that session", arguments: SessionReferenceForm.allCases)
    func shareWithAReferenceSharesThatSession(_ form: SessionReferenceForm) async throws {
        let directory = InMemorySessionDirectory()
        let other = Fixtures.summary(title: Self.otherTitle)
        directory.register(other)
        let sharer = RecordingSessionSharer()

        _ = try await Self.callAsCaller(Self.shareOp, [("id", form.text(for: other))], sharer: sharer, in: directory)

        #expect(await sharer.calls == [.share(other.id, .defaults)])
    }

    @Test("add share that asks for anyone with the link, when the share stays private, says why")
    func addThatStaysPrivateSaysWhy() async throws {
        let output = try await Self.callAsCaller(
            Self.shareOp, [("anyoneWithLink", true)], sharer: RecordingSessionSharer(keepsPrivate: true))

        #expect(output.contains(SessionsToolText.stayedPrivate), "\(output)")
    }

    @Test("edit share that asks for anyone with the link, when the share stays private, says why")
    func editThatStaysPrivateSaysWhy() async throws {
        let (_, output) = try await Self.callAsSharedCaller(
            Self.updateOp, [("anyoneWithLink", true)], sharer: RecordingSessionSharer(keepsPrivate: true))

        #expect(output.contains(SessionsToolText.stayedPrivate), "\(output)")
    }

    @Test("add share with no access asks for anyone with the link, so a share that stays private says why")
    func addWithTheDefaultAccessThatStaysPrivateSaysWhy() async throws {
        let output = try await Self.callAsCaller(Self.shareOp, sharer: RecordingSessionSharer(keepsPrivate: true))

        #expect(output.contains(SessionsToolText.stayedPrivate), "\(output)")
    }

    /// One call whose request agrees with the result: the op, the fields, whether the sharer keeps
    /// each share private, and the sentence of a call that succeeded.
    static let agreeingCalls: [(op: String, fields: [(String, Bool)], keepsPrivate: Bool, done: String)] = [
        (shareOp, [("anyoneWithLink", true)], false, "Shared session"),
        (shareOp, [("anyoneWithLink", false)], true, "Shared session"),
        (updateOp, [("anyoneWithLink", false)], true, "Updated the share"),
        (updateOp, [("thoughts", false)], true, "Updated the share"),
    ]

    @Test("a share answer that agrees with the request does not say why a share stayed private", arguments: agreeingCalls)
    func anAnswerThatAgreesHasNoSentence(
        call: (op: String, fields: [(String, Bool)], keepsPrivate: Bool, done: String)
    ) async throws {
        let sharer = RecordingSessionSharer(keepsPrivate: call.keepsPrivate)
        let fields = call.fields.map { ($0.0, $0.1 as any ConvertibleToGeneratedContent) }

        let output: String
        switch call.op {
        case Self.shareOp: output = try await Self.callAsCaller(call.op, fields, sharer: sharer)
        case Self.updateOp: output = try await Self.callAsSharedCaller(call.op, fields, sharer: sharer).output
        default:
            Issue.record("No case for the op \(call.op).")
            return
        }

        // The call succeeded, with the access that the sharer gave: an error answer also has no sentence.
        let access = call.keepsPrivate ? "only the invited people" : "anyone with the link"
        #expect(output.contains(call.done), "\(output)")
        #expect(output.contains(access), "\(output)")
        #expect(!output.contains(SessionsToolText.stayedPrivate), "\(output)")
    }

    @Test("add share of a session that has a share makes no new share")
    func shareOfASharedSessionMakesNoNewShare() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, _) = try await Self.callAsSharedCaller(
            Self.shareOp, [("thoughts", true)], options: Self.otherOptions, sharer: sharer)

        #expect(await sharer.calls == [.share(callerID, Self.otherOptions)])
    }

    @Test("add share of a session that has a share gives SHARE_EXISTS with the link of that share")
    func shareOfASharedSessionGivesShareExists() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, output) = try await Self.callAsSharedCaller(
            Self.shareOp, options: Self.otherOptions, sharer: sharer)

        let existing = RecordingSessionSharer.share(of: callerID, options: Self.otherOptions)
        #expect(output == SessionsToolText.shareExists(existing, of: callerID))
        #expect(output.contains(RecordingSessionSharer.url(of: callerID).absoluteString), "output was: \(output)")
    }

    @Test("the shared add of a session that has a share throws the code SHARE_EXISTS")
    func theSharedAddThrowsShareExists() async throws {
        let sharer = RecordingSessionSharer()
        let target = ULID()
        _ = try await sharer.share(target, options: .defaults)

        let refusal = await #expect(throws: SessionsRefusal.self) {
            try await SessionsToolContext.addShare(of: target, options: .defaults, with: sharer)
        }

        #expect(refusal?.code == "SHARE_EXISTS")
    }

    // MARK: - show share

    @Test("show share gives the link and the state of the share, and changes nothing")
    func showShareGivesTheShare() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, output) = try await Self.callAsSharedCaller(
            Self.showOp, options: Self.otherOptions, sharer: sharer)

        let existing = RecordingSessionSharer.share(of: callerID, options: Self.otherOptions)
        #expect(output == SessionsToolText.shareAnswer(existing, of: callerID, change: .shown))
        #expect(await sharer.calls == [.share(callerID, Self.otherOptions)])
    }

    @Test("show share of a session with no share gives NOT_SHARED")
    func showWithNoShareIsNotShared() async throws {
        let output = try await Self.callAsCaller(Self.showOp, sharer: RecordingSessionSharer())

        #expect(output.contains(Self.notSharedWords), "output was: \(output)")
    }

    // MARK: - The answer

    @Test("the answer of a share operation gives the URL of the share")
    func theAnswerGivesTheURL() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, output) = try await Self.callAsSharedCaller(Self.updateOp, sharer: sharer)

        #expect(output.contains(RecordingSessionSharer.url(of: callerID).absoluteString), "output was: \(output)")
    }

    /// One fact of the state of a share, and the words of the answer that
    /// tell it for ``SessionsToolShareTests/otherOptions``.
    enum ShareStateFact: String, CaseIterable, Sendable {
        /// Only the invited people can open the share.
        case access = "Who can open it: only the invited people."
        /// The share has no thoughts.
        case thoughts = "Thoughts: not in the share."
        /// The share has no tool output.
        case toolOutput = "Tool output: not in the share."
    }

    @Test("the answer of add share gives the state of the share", arguments: ShareStateFact.allCases)
    func theAnswerGivesTheState(_ fact: ShareStateFact) async throws {
        let output = try await Self.callAsCaller(
            Self.shareOp,
            Self.otherOptionFields,
            sharer: RecordingSessionSharer())

        #expect(output.contains(fact.rawValue), "output was: \(output)")
    }

    @Test("the answer of add share does not give the content of the share")
    func theAnswerDoesNotGiveTheContent() async throws {
        let output = try await Self.callAsCaller(Self.shareOp, sharer: RecordingSessionSharer())

        #expect(!output.contains(RecordingSessionSharer.content), "output was: \(output)")
    }

    // MARK: - edit share

    @Test("edit share turns on keepUpdated of a share that was saved with it off")
    func updateTurnsOnKeepUpdated() async throws {
        let sharer = RecordingSessionSharer()
        var saved = Self.otherOptions
        saved.keepUpdated = false

        let (callerID, _) = try await Self.callAsSharedCaller(Self.updateOp, options: saved, sharer: sharer)

        #expect(await sharer.calls.last == .update(callerID, Self.otherOptions))
    }

    @Test("the answer of a share does not tell Keep Updated: a share always stays updated")
    func theAnswerDoesNotTellKeepUpdated() async throws {
        let output = try await Self.callAsCaller(Self.shareOp, sharer: RecordingSessionSharer())

        #expect(!output.contains("Keep Updated"), "output was: \(output)")
    }

    @Test("edit share with no option takes a new snapshot with the options of the share")
    func updateKeepsTheOptions() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, _) = try await Self.callAsSharedCaller(
            Self.updateOp, options: Self.otherOptions, sharer: sharer)

        #expect(await sharer.calls.last == .update(callerID, Self.otherOptions))
    }

    @Test("edit share with options changes them, and keeps each option that it does not give")
    func editChangesTheGivenOptions() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, _) = try await Self.callAsSharedCaller(
            Self.updateOp, [("thoughts", false), ("includeToolOutput", false)], sharer: sharer)

        let expected = SessionShareOptions(includeThoughts: false, includeToolOutput: false, anyoneWithLink: true)
        #expect(await sharer.calls.last == .update(callerID, expected))
    }

    @Test("edit share of a session with no share gives NOT_SHARED and updates nothing")
    func updateWithNoShareIsNotShared() async throws {
        let sharer = RecordingSessionSharer()

        let output = try await Self.callAsCaller(Self.updateOp, sharer: sharer)

        #expect(output.contains(Self.notSharedWords), "output was: \(output)")
        #expect(await sharer.calls.isEmpty)
    }

    // MARK: - remove share

    @Test("remove share stops the share of the caller session")
    func stopSharingStopsTheShare() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, _) = try await Self.callAsSharedCaller(Self.stopOp, sharer: sharer)

        #expect(await sharer.calls.last == .stop(callerID))
    }

    @Test("remove share of a session with no share gives NOT_SHARED and stops nothing")
    func stopWithNoShareIsNotShared() async throws {
        let sharer = RecordingSessionSharer()

        let output = try await Self.callAsCaller(Self.stopOp, sharer: sharer)

        #expect(output.contains(Self.notSharedWords), "output was: \(output)")
        #expect(await sharer.calls.isEmpty)
    }

    @Test("the shared remove of a session with no share throws the code NOT_SHARED")
    func theSharedStopThrowsNotShared() async throws {
        let refusal = await #expect(throws: SessionsRefusal.self) {
            try await SessionsToolContext.removeShare(of: ULID(), with: RecordingSessionSharer())
        }

        #expect(refusal?.code == "NOT_SHARED")
    }

    // MARK: - No sharer and a failing sharer

    @Test(
        "each share operation with no sharer gives the corrective of SHARING_UNAVAILABLE",
        arguments: [showOp, shareOp, updateOp, stopOp])
    func eachOperationWithNoSharerIsUnavailable(_ op: String) async throws {
        let output = try await Self.callAsCaller(op, sharer: nil)

        #expect(output == SessionsToolText.noSharer)
    }

    @Test("the shared check of no sharer throws the code SHARING_UNAVAILABLE")
    func theSharedCheckThrowsSharingUnavailable() throws {
        let refusal = #expect(throws: SessionsRefusal.self) {
            try SessionsToolContext.requiredSharer(nil)
        }

        #expect(refusal?.code == "SHARING_UNAVAILABLE")
    }

    /// One share operation whose sharer fails at one step.
    struct FailedStepCase: Sendable, CustomTestStringConvertible {
        /// The op string.
        let op: String

        /// The step of the sharer that fails.
        let step: SessionSharerStep

        /// The name of the case.
        var testDescription: String { "\(op) failing at \(step)" }

        /// A sharer that fails at ``step``: at the read of the share, or at
        /// the call after a read that gives a share for an update and a stop
        /// and none for a new share.
        ///
        /// - Parameter failure: The error of the failing call.
        /// - Returns: The sharer.
        func sharer(failing failure: SessionSharerFailure) -> FailingSessionSharer {
            let share = RecordingSessionSharer.share(of: ULID(), options: .defaults)
            return FailingSessionSharer(
                failure: failure, failsRead: step == .read, readShare: step == .share ? nil : share)
        }
    }

    @Test(
        "a share operation whose sharer fails gives the corrective of the failed step",
        arguments: [
            FailedStepCase(op: showOp, step: .read),
            FailedStepCase(op: shareOp, step: .read), FailedStepCase(op: shareOp, step: .share),
            FailedStepCase(op: updateOp, step: .read), FailedStepCase(op: updateOp, step: .update),
            FailedStepCase(op: stopOp, step: .read), FailedStepCase(op: stopOp, step: .stop),
        ])
    func aFailedStepGivesItsCorrective(_ failed: FailedStepCase) async throws {
        let failure = SessionSharerFailure(description: Self.failureText)
        let directory = InMemorySessionDirectory()
        let tool = try SessionsTool(directory: directory, sharer: failed.sharer(failing: failure))

        let (callerID, output) = try await Fixtures.asCaller(in: directory) { callerID in
            (callerID, try await tool.call(arguments: Fixtures.payload(failed.op)))
        }

        #expect(output == SessionsToolText.shareFailed(callerID, step: failed.step, error: failure))
    }

    @Test("only the corrective of a failed new share tells not to share again", arguments: SessionSharerStep.allCases)
    func onlyANewShareWarnsOfASecondLink(_ step: SessionSharerStep) {
        let text = SessionsToolText.shareFailed(ULID(), step: step, error: SessionSharerFailure(description: "x"))

        #expect(text.contains("second link") == (step == .share), "text: \(text)")
    }

    @Test("the shared share with a failing sharer throws the code SHARE_FAILED")
    func theSharedShareThrowsShareFailed() async throws {
        let sharer = FailingSessionSharer(failure: SessionSharerFailure(description: Self.failureText))

        let refusal = await #expect(throws: SessionsRefusal.self) {
            try await SessionsToolContext.addShare(of: ULID(), options: .defaults, with: sharer)
        }

        #expect(refusal?.code == "SHARE_FAILED")
    }

    @Test("add share with no caller session gives a corrective and shares nothing")
    func shareWithNoCallerIsACorrective() async throws {
        let sharer = RecordingSessionSharer()
        let tool = try SessionsTool(directory: InMemorySessionDirectory(), sharer: sharer)

        _ = try await tool.call(arguments: Fixtures.payload(Self.shareOp))

        #expect(await sharer.calls.isEmpty)
    }

    // MARK: - Aliases

    @Test("the verb create is an alias of add for a share")
    func createIsAnAliasOfAdd() async throws {
        let sharer = RecordingSessionSharer()

        _ = try await Self.callAsCaller("create share", sharer: sharer)

        #expect(await sharer.calls.count == 1)
    }

    @Test("unshare session is an alias of remove share", arguments: ["unshare session", "unshareSession"])
    func unshareIsAnAliasOfRemove(_ op: String) async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, output) = try await Self.callAsSharedCaller(op, sharer: sharer)

        #expect(output == SessionsToolText.sharingStopped(callerID))
        #expect(await sharer.calls.last == .stop(callerID))
    }

    @Test("the old share names are not operations, and share nothing", arguments: ["share session", "stop sharing"])
    func theOldShareNamesShareNothing(_ op: String) async throws {
        let sharer = RecordingSessionSharer()

        _ = try? await Self.callAsCaller(op, sharer: sharer)

        #expect(await sharer.calls.isEmpty)
    }

    @Test("the verb refresh is an alias of edit for a share")
    func refreshIsAnAliasOfUpdate() async throws {
        let sharer = RecordingSessionSharer()

        let (callerID, _) = try await Self.callAsSharedCaller("refresh share", sharer: sharer)

        #expect(await sharer.calls.last == .update(callerID, .defaults))
    }

    @Test("the parameter includeThoughts is an alias of thoughts")
    func includeThoughtsIsAnAliasOfThoughts() async throws {
        let sharer = RecordingSessionSharer()

        _ = try await Self.callAsCaller(Self.shareOp, [("includeThoughts", false)], sharer: sharer)

        #expect(await sharer.calls.map(\.options?.includeThoughts) == [false])
    }

    // MARK: - The host API

    @Test("a tool with no sharer uses the sharer that the endpoint of its directory keeps")
    func aToolWithNoSharerUsesTheSharerOfTheEndpoint() async throws {
        let directory = InMemorySessionDirectory()
        let sharer = RecordingSessionSharer()
        let endpoint = SessionsGraph.endpoint(of: directory, sharer: sharer)

        _ = try await Self.callAsCaller(Self.shareOp, sharer: nil, in: directory)
        withExtendedLifetime(endpoint) {}

        #expect(await sharer.calls.count == 1)
    }

    @Test("the default stream of the share changes finishes with no element")
    func theDefaultShareChangesFinishWithNoElement() async {
        let sharer = FailingSessionSharer(failure: SessionSharerFailure(description: Self.failureText))

        let first = await sharer.shareChanges().first { _ in true }

        #expect(first == nil)
    }
}

extension SessionSharerCall {
    /// The options of a share or an update call, or `nil` for a stop.
    var options: SessionShareOptions? {
        switch self {
        case .share(_, let options), .update(_, let options):
            options
        case .stop:
            nil
        }
    }
}
