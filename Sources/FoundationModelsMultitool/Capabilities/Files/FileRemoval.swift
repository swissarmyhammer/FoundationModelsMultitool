// `FileRemoval` — how the `delete` and `removeDirectory` verbs take an entry
// away: a delete for good, or a move to the macOS Trash.
//
// The verbs of the files capability delete (`FileRemoval.delete`, their
// default). The `trash file` operation of the `files` tool gives them
// `FileRemoval.Trash`, so it has the checks of the verbs and moves the entry
// to the Trash instead (the decision of the user, 2026-12-08).

import Foundation
import Synchronization

/// How a verb takes an entry away.
struct FileRemoval: Sendable {
    /// Takes the entry at a URL away.
    let remove: @Sendable (URL) throws -> Void

    /// A delete for good, with `FileManager.removeItem(at:)`: the removal of
    /// the verbs of the files capability.
    static let delete = FileRemoval { url in
        try FileManager.default.removeItem(at: url)
    }

    /// A move to the macOS Trash, with
    /// `FileManager.trashItem(at:resultingItemURL:)`, that keeps the URL in
    /// the Trash that the system gives.
    final class Trash: Sendable {
        /// The URL of the entry in the Trash, after a move.
        private let resultingURL = Mutex<URL?>(nil)

        /// The removal that moves the entry to the Trash.
        var removal: FileRemoval {
            FileRemoval { [self] url in
                var resulting: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
                keep(resulting as URL?)
            }
        }

        /// The path of the entry in the Trash, or `nil` before a move or when
        /// the system gives no URL.
        var resultingPath: String? {
            resultingURL.withLock { $0?.path }
        }

        /// Keeps the URL in the Trash of the last move.
        ///
        /// - Parameter url: The URL, or `nil` when the system gives none.
        private func keep(_ url: URL?) {
            resultingURL.withLock { $0 = url }
        }
    }
}
