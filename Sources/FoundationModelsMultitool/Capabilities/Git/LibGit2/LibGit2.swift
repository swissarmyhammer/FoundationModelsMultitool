// `LibGit2` — the start call and the error check of the libgit2 C API.
//
// git.md § "Decisions", item 10: one internal Swift layer in
// `Capabilities/Git/LibGit2/` holds all the C calls of the git capability. It
// calls `git_libgit2_init` one time, it owns each C pointer, and it changes
// each negative return code into a Swift error with the text of
// `git_error_last`. No verb calls the C API directly.
//
// `Marketplace/Git/LibGit2Transport.swift` in FoundationModelsExtras is the
// model for the start call and for the error text. Both packages link the same
// `swift-libgit2` package, thus both read one libgit2 in one process.
//
// The verb tasks add their own functions to this layer, beside
// `LibGit2Repository`.
//
// The cancel of a task: each libgit2 call is blocking, and a call of
// `runCode` that ends cancels the task of each inner call. Thus each loop of
// the layer over commits, files, lines, or diffs reads the cancel of its
// task with ``LibGit2/checkCancellation()``. Where libgit2 has a callback
// that can end its own loop, the layer gives one that reads the cancel too
// (``LibGit2/cancelStatus``). The functions that have no such callback say
// so in a comment at the call.

import libgit2

/// The start call and the error check that each call of the `LibGit2` layer
/// uses.
///
/// A namespace, not a value: libgit2 keeps its own state for the process, and
/// this type only starts it and reads its errors.
enum LibGit2 {

    /// Starts libgit2 one time for the process. The value is the start count,
    /// or a negative libgit2 error code.
    ///
    /// A `static let` is initialized one time, and the runtime makes the
    /// initialization safe across threads. Thus `git_libgit2_init` runs one
    /// time, however many calls reach ``start()`` first.
    private static let libraryStartCount: Int32 = git_libgit2_init()

    /// The text of a ``LibGit2Error`` when libgit2 recorded no error text.
    ///
    /// The header of libgit2 1.9 says that `git_error_last()` is never NULL.
    /// The guard stays, thus a later libgit2 that breaks that promise gives
    /// this text and not a crash.
    private static let missingErrorText = "libgit2 gave no error text"

    /// The value that a libgit2 test function returns for true, for example
    /// `git_oid_is_zero`, `git_repository_head_unborn`, and
    /// `git_reference_is_branch`.
    static let trueValue: Int32 = 1

    /// The number of hex characters of a full sha: `GIT_OID_SHA1_HEXSIZE`.
    /// libgit2 1.9 has SHA-256 object names only with
    /// `GIT_EXPERIMENTAL_SHA256`, and this package does not build with it.
    static let shaHexLength = Int(GIT_OID_SHA1_HEXSIZE)

    /// The status that a callback of the layer returns to stop the loop of
    /// libgit2 after a cancel: `GIT_EUSER`, which libgit2 never makes itself.
    static let cancelStatus = GIT_EUSER.rawValue

    /// The status that a callback of the layer returns to let the loop of
    /// libgit2 go on.
    static let continueStatus = GIT_OK.rawValue

    /// The text of the error for a call whose task was cancelled.
    private static let cancelledText = "the task of the call was cancelled"

    /// The error for a call whose task was cancelled.
    static let cancelled = LibGit2Error(code: cancelStatus, message: cancelledText)

    /// Starts libgit2, or throws when it cannot start.
    ///
    /// Each entry point of the layer calls this before its first libgit2 call.
    ///
    /// - Throws: ``LibGit2Error`` when `git_libgit2_init` failed.
    static func start() throws(LibGit2Error) {
        try check(libraryStartCount)
    }

    /// Throws a ``LibGit2Error`` when `status` is a libgit2 error code.
    ///
    /// Read the error text on the same thread, directly after the failed
    /// call: libgit2 keeps the last error for each thread.
    ///
    /// - Parameter status: The code that the libgit2 call returned. A value
    ///   below `GIT_OK` is an error.
    /// - Throws: ``LibGit2Error`` with `status` and the text of the last
    ///   libgit2 error.
    static func check(_ status: Int32) throws(LibGit2Error) {
        guard status < GIT_OK.rawValue else { return }
        if status == cancelStatus { try checkCancellation() }
        throw LibGit2Error(code: status, message: lastErrorMessage())
    }

    /// Throws ``cancelled`` when the task of the call is cancelled.
    ///
    /// Each loop of the layer calls this at each step. A libgit2 call that a
    /// callback of the layer stopped calls it too (``check(_:)``): the call
    /// then returns ``cancelStatus``, and the error is the cancel. Any other
    /// failure keeps its own code, also in a cancelled task, thus
    /// `GIT_ENOTFOUND` stays a "not found".
    ///
    /// - Throws: ``cancelled`` when the task is cancelled.
    static func checkCancellation() throws(LibGit2Error) {
        guard Task.isCancelled else { return }
        throw cancelled
    }

    /// The status for a callback of libgit2: ``cancelStatus`` when the task
    /// of the call is cancelled, else ``continueStatus``.
    ///
    /// libgit2 runs the callback on the thread of the call, thus the task of
    /// the call is the current task.
    static var callbackStatus: Int32 {
        Task.isCancelled ? cancelStatus : continueStatus
    }

    /// Runs one libgit2 call that makes an object, and gives the object.
    ///
    /// - Parameter call: The libgit2 call. It writes the object into its
    ///   argument, and returns the libgit2 status.
    /// - Returns: The object. The caller owns it and frees it.
    /// - Throws: ``LibGit2Error`` when the call fails, or when it gives no
    ///   object.
    static func makeHandle(_ call: (_ handle: inout OpaquePointer?) -> Int32) throws(LibGit2Error) -> OpaquePointer {
        var handle: OpaquePointer?
        try check(call(&handle))
        guard let handle else {
            throw LibGit2Error(code: GIT_ERROR.rawValue, message: lastErrorMessage())
        }
        return handle
    }

    /// The text of the last libgit2 error on this thread.
    private static func lastErrorMessage() -> String {
        guard let error = git_error_last(), let message = error.pointee.message else {
            return missingErrorText
        }
        return String(cString: message)
    }
}
