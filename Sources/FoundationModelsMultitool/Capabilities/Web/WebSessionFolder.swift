// `WebSessionFolder` — the folder of the pages that one session downloaded.
//
// A fetch of the web capability downloads the page to a file and answers with
// the path of that file. This type is the one folder of those files. It is the
// temporary folder of the session, outside the project tree:
// `<temporary folder of the user>/.web/<session id>/`. The session id is a new
// UUID, thus two sessions never share a folder.
//
// The folder is made at the first write, with the permissions of
// ``UserFolder/privateMode``. It is removed with the session: the last holder
// of the object releases it, and its `deinit` removes the folder and the
// files in it. The builder of a session (`MultiTool.Builder`) holds the one
// object, gives it to the web capability (which writes the pages), and adds
// its URL to the additional roots of the files capability (which reads the
// pages). A host that registers the capabilities itself does the same.

import Foundation
import Synchronization

/// The temporary folder of the pages of one session, which goes away with the
/// session.
///
/// The object is the lifetime of the folder. The web capability holds it, and
/// so does the builder that made it, thus the folder lives as long as the
/// session that can read its files, and no longer. A crash of the process
/// leaves the folder in the temporary folder of the user, where the system
/// removes it.
public final class WebSessionFolder: Sendable {
    /// The name of the folder of all sessions, in the temporary folder of the
    /// user. It is beside the `.shell` folder of the shell capability.
    private static let parentName = ".web"

    /// The folder of this session. It does not exist until the first page is
    /// written. A host gives this URL to the files capability as an
    /// additional root, so that the files tools can read the pages.
    public let url: URL

    /// The number of the next page file of this session.
    private let pageCount = Mutex(0)

    /// Makes the folder object of a new session. It makes nothing on the disk.
    public init() {
        url = UserFolder.inTemporaryFolder(named: Self.parentName)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    deinit {
        // The session is over. A folder that is not there, or a file that
        // does not go, leaves nothing to do: the system cleans its temporary
        // folder.
        try? FileManager.default.removeItem(at: url)
    }

    /// The number of the next page file. The first number is 1. It makes the
    /// name of each page file of the session different, also for two fetches
    /// of one URL.
    ///
    /// - Returns: The number.
    func nextPageNumber() -> Int {
        pageCount.withLock { count in
            count += 1
            return count
        }
    }

    /// Writes a new file in the folder, and makes the folder when it is not
    /// there.
    ///
    /// - Parameters:
    ///   - contents: The bytes of the file.
    ///   - name: The name of the file, with its extension.
    /// - Returns: The URL of the file.
    /// - Throws: ``PageFileFailure`` when the system cannot make the folder
    ///   or the file, also when the file is already there.
    func makeFile(_ contents: Data = Data(), named name: String) throws(PageFileFailure) -> URL {
        let file = url.appendingPathComponent(name)
        try PageFileFailure.wrapping {
            try UserFolder.makePrivate(url)
            try contents.write(to: file, options: .withoutOverwriting)
        }
        return file
    }
}
