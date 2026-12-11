// `ReadReach` — the files that one call reaches, and the second question to
// the check of the host about them (card ^x8gjq51).
//
// The check of the host runs before a call, with the arguments of the call. A
// rule about a folder selects a call by the paths in those arguments. The
// arguments of a search of the session folder, of a diff, of a git read or of
// a listing name no file that the call reads. So the check of the host cannot
// select them, and the rule does not stop the read.
//
// Thus each engine that reads the content of files, or gives a result that
// depends on it (a text, a count, a total, a hit or a miss, the list of the
// changed files), records each file that it reaches (``ReadReach/note(_:)``).
// A search records each file that it searches, not only each file with a hit,
// so a hit and a miss tell nothing. Before the result leaves the call, each
// check that allowed the call gets it a second time: the same call, with the
// same arguments, and the absolute path of each reached file under
// ``ReadReach/pathsKey``. When a check denies it, the call gives no result. A
// change that shows data (a patch) asks before it writes
// (``ReadReach/require(_:)``).
//
// The question fails closed:
// - the files cannot be listed (``ReadReach/noteUnlisted()``): no result;
// - the host has a check, and none can be asked about the call: no result.
//
// A call that gives only the names of files and reads no content (`glob`, a
// listing with no text) records nothing. The first question about a file
// operation already has the files that its arguments name, under the same key
// (`TouchedPaths`).
//
// This file copies no logic of a rule engine: the host decides what a path
// means for its rules.

import Foundation
import FoundationModelsExtras
import Synchronization

/// The questions that the end of a call asks about the files that it reached:
/// one for each check of the host that allowed the call.
final class ReadQuestions: Sendable {
    /// Asks one check about the reached files, each as an absolute path.
    /// It throws when the check denies the read.
    typealias Question = @Sendable (_ paths: [String]) async throws -> Void

    /// The questions, in the order of the checks.
    private let questions = Mutex<[Question]>([])

    /// Adds the question of one check that allowed the call.
    ///
    /// - Parameter question: The question.
    func add(_ question: @escaping Question) {
        questions.withLock { $0.append(question) }
    }

    /// Asks each question about some files.
    ///
    /// - Parameter paths: The files, each as an absolute path.
    /// - Throws: The denial of the first check that denies, or
    ///   ``ReadReachRefusal/noCheck`` when there is no question: the host has
    ///   a check, and it cannot be asked about this call.
    func ask(about paths: [String]) async throws {
        let all = questions.withLock { $0 }
        guard !all.isEmpty else {
            throw ReadReachRefusal.noCheck
        }
        for question in all {
            try await question(paths)
        }
    }
}

/// The files that one running call reaches.
///
/// ``asking(_:during:)`` binds it around the work of a call. An engine below
/// that work records the files with the static functions, which do nothing in
/// a call that no check of the host sees.
final class ReadReach: Sendable {
    /// The key of the files of a call in its arguments: a list of absolute
    /// paths. The first question about a file operation has the files that its
    /// arguments name, as they resolve (``TouchedPaths``). The second question
    /// has those and the files that the call reached.
    static let pathsKey = "readPaths"

    /// The reach of the running call, or `nil` when no check sees the call.
    @TaskLocal private static var current: ReadReach?

    /// The recorded files, and whether some files cannot be listed.
    private struct Reached {
        /// The absolute paths, each as its UTF-8 bytes: two paths that Swift calls equal can be two files, for
        /// example in a git repository, and a rule about each one must get it.
        var paths: Set<[UInt8]> = []

        /// `true` when the call reached files that it cannot list.
        var isUnlisted = false
    }

    /// What the call reached until now.
    private let reached = Mutex(Reached())

    /// The questions about this call.
    private let questions: ReadQuestions

    /// The reach of the call around this call, or `nil`: a `tools.graphql`
    /// call of a snippet runs inside the call of the binding.
    private let outer: ReadReach?

    /// Makes the reach of one call.
    ///
    /// - Parameters:
    ///   - questions: The questions about the call.
    ///   - outer: The reach of the call around it, or `nil`.
    private init(questions: ReadQuestions, outer: ReadReach?) {
        self.questions = questions
        self.outer = outer
    }

    /// `true` when a check of the host sees the running call.
    static var isOpen: Bool {
        current != nil
    }

    /// Runs the work of one call, and asks about the files that it reached
    /// before it gives the result. The question comes also when the work
    /// throws, because an error can depend on the content of a file.
    ///
    /// - Parameters:
    ///   - questions: The questions about the call. The work can add to them,
    ///     with ``answer(with:)``.
    ///   - work: The work of the call.
    /// - Returns: The result of the work, when each check allows its reads.
    /// - Throws: The denial of a check, ``ReadReachRefusal``,
    ///   `CancellationError`, or the error of the work.
    static func asking<Value: Sendable>(
        _ questions: ReadQuestions, during work: @Sendable () async throws -> Value
    ) async throws -> Value {
        let reach = ReadReach(questions: questions, outer: current)
        let result: Result<Value, any Error>
        do {
            result = .success(try await $current.withValue(reach) { try await work() })
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            result = .failure(error)
        }
        try await reach.askAboutTheRecordedFiles()
        return try result.get()
    }

    /// Adds the question of a check that allowed the running call.
    ///
    /// - Parameter question: The question.
    static func answer(with question: @escaping ReadQuestions.Question) {
        current?.questions.add(question)
    }

    /// Records files that the running call reaches: it reads their content,
    /// or its result depends on it. A path through a symbolic link records
    /// the file that it goes to as well, because a read follows the link.
    ///
    /// - Parameter paths: The files, each as an absolute path.
    static func note(_ paths: some Sequence<String>) {
        guard isOpen else {
            return
        }
        let all = withTargets(paths)
        for reach in chain {
            reach.reached.withLock { $0.paths.formUnion(all) }
        }
    }

    /// Records that the running call reaches files that it cannot list. The
    /// call then gives no result.
    static func noteUnlisted() {
        for reach in chain {
            reach.reached.withLock { $0.isUnlisted = true }
        }
    }

    /// Asks each check now about files that the running call is about to
    /// reach, so that a change does not occur when a check denies it.
    ///
    /// - Parameter paths: The files, each as an absolute path.
    /// - Throws: The denial of a check, or ``ReadReachRefusal``.
    static func require(_ paths: [String]) async throws {
        guard isOpen, !paths.isEmpty else {
            return
        }
        let all = pathsOfQuestion(paths)
        for reach in chain {
            try await reach.questions.ask(about: all)
        }
    }

    /// The paths of a question about some files: each path and its target
    /// (`withTargets(_:)`), each one time by its bytes, in the order of the
    /// bytes.
    ///
    /// - Parameter paths: The files, each as an absolute path.
    /// - Returns: The paths of the question.
    static func pathsOfQuestion(_ paths: some Sequence<String>) -> [String] {
        texts(of: withTargets(paths))
    }

    /// Each path, and the path that it goes to when a part of it is a
    /// symbolic link, also when nothing is there (`reachedPath(_:)`).
    ///
    /// - Parameter paths: The paths.
    /// - Returns: The paths and their targets, each as its UTF-8 bytes.
    private static func withTargets(_ paths: some Sequence<String>) -> Set<[UInt8]> {
        paths.reduce(into: Set<[UInt8]>()) { all, path in
            all.insert(Array(path.utf8))
            all.insert(Array(reachedPath(path).utf8))
        }
    }

    /// The paths of a question, in the order of their bytes.
    ///
    /// - Parameter paths: The paths, each as its UTF-8 bytes.
    /// - Returns: The paths as texts.
    private static func texts(of paths: Set<[UInt8]>) -> [String] {
        paths.sorted { first, second in first.lexicographicallyPrecedes(second) }
            .map { path in String(decoding: path, as: UTF8.self) }
    }

    /// The reach of the running call, then of each call around it.
    private static var chain: some Sequence<ReadReach> {
        sequence(first: current) { $0?.outer }.lazy.compactMap { $0 }
    }

    /// Asks the questions about the recorded files.
    ///
    /// - Throws: The denial of a check, ``ReadReachRefusal``, or
    ///   `CancellationError` when the call was cancelled during a check.
    private func askAboutTheRecordedFiles() async throws {
        let recorded = reached.withLock { $0 }
        guard !recorded.isUnlisted else {
            throw ReadReachRefusal.unlistedFiles
        }
        guard !recorded.paths.isEmpty else {
            return
        }
        try await questions.ask(about: Self.texts(of: recorded.paths))
        try Task.checkCancellation()
    }
}

/// A refusal of a read that no check of the host can decide. The result of the
/// call does not leave it.
enum ReadReachRefusal: CodedError, Equatable, CustomStringConvertible, LocalizedError {
    /// The code of each refusal.
    static let notCheckedCode = "READ_NOT_CHECKED"

    /// The call reached files that it cannot list.
    case unlistedFiles

    /// The host has a check, and it cannot be asked about this call.
    case noCheck

    /// The code of the refusal.
    var code: String {
        Self.notCheckedCode
    }

    /// What is wrong, and what the caller can do.
    var message: String {
        let cause =
            switch self {
            case .unlistedFiles: "The files that this call reads cannot be listed"
            case .noCheck: "No check of the host can be asked about the files that this call reads"
            }
        return cause + ", so a rule about a file cannot be checked. The call gives no result. Do not call it again; "
            + "read the files by their paths, or tell the user."
    }

    /// The text that a snippet reads: the code and the message.
    var description: String {
        "\(code): \(message)"
    }

    /// The same text as ``description``, for a host that reads a
    /// `LocalizedError`.
    var errorDescription: String? { description }
}
