// `ShellStore` — the shell history several capabilities of one process share.
//
// An ACP host runs several sessions in one process, and the sessions that
// stand in one working directory share ONE shell store: one history,
// one list of command records. The host makes one `ShellStore` for each such
// directory and hands it to `ShellCapability.init(store:...)` for each session.
// The confinement, the live view of the output and the default working
// directory stay per capability, thus per session; only the store is shared.
//
// Every capability on one store reaches the one `ShellState` actor, thus
// `tools.shell.getLines` and `tools.shell.grepHistory` of each session see
// every command of the store. The command ids need no partition: each one is
// the completion token the run plane mints, a ULID no other run shares.

import Foundation

/// One shell history — its command records and their output — that any
/// number of `ShellCapability` values share.
///
/// ```swift
/// let store = try ShellStore(storeDirectory: cwd.appendingPathComponent(".shell"))
/// let sessionA = ShellCapability(store: store, defaultWorkingDirectory: cwd)
/// let sessionB = ShellCapability(store: store, defaultWorkingDirectory: cwd)
/// // sessionB's getLines reads what sessionA's execute ran.
/// ```
public final class ShellStore: Sendable {

    /// The history actor every capability on this store reads and writes.
    let state: ShellState

    /// The directory of the store: the directory the caller asked for, or the
    /// default directory when the caller gave none or that one did not prepare.
    ///
    /// The output of a command is in this directory, unless the host gives its
    /// call a folder (`ToolContext.toolOutputFolder`). See
    /// `ShellCommandOutput` for who removes it.
    public var directory: URL { state.directory }

    /// Makes a store over one directory.
    ///
    /// **This initializer throws**, for the reason `ShellCapability.init`
    /// throws: the store prepares a directory on disk, and a store that cannot
    /// prepare has nowhere to record a run.
    ///
    /// The store kills the shell children that a crashed host left in the same
    /// directory, one time, before the initializer returns. It also removes the
    /// process records of these children, in each directory, because a record is
    /// not output: it only tells a later store which child it must end.
    ///
    /// **Who removes the output.** In a directory that the caller gives, the
    /// store removes no output: not at its end, and not after a crash. The
    /// caller removes it. In the default directory, the store removes its own
    /// output at its end, and the next store removes the output of each process
    /// that is not alive. This is also the case when the given directory did not
    /// prepare and the store took the default.
    ///
    /// The file `log` of an earlier version can be in the directory. Nothing
    /// reads it now, and no code removes it.
    ///
    /// - Parameter storeDirectory: The directory the output of each run is
    ///   written into. The default, `nil`, takes `.shell` in the temporary
    ///   folder of the user. A store that cannot prepare in the given directory
    ///   also takes that default rather than throwing.
    /// - Throws: What `ShellState` throws when no directory prepares.
    public init(storeDirectory: URL? = nil) throws {
        state = try ShellState(preferredDirectory: storeDirectory)
        state.reapLeftovers()
    }
}
