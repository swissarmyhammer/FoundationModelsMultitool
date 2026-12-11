import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Holds every entry of the nine-entry files-and-shell surface to naming the
/// work a person brings to it, and not only the mechanism it implements.
///
/// **Why this suite exists.** `APISurface.Entry.summaryBlock` is the whole of
/// what the selection tier reads about a tool: the `// tools.<path>` banner and
/// the tool's `description`, with no parameter line and no signature. A
/// description that says only what the verb does — "starts one shell command in
/// the background and answers at once with its completion token" — gives the
/// selection model nothing to match a plain-language request against. Card
/// `^p06rh7z` measured that: over fifteen queries written from a task
/// description alone, `shell.getLines` and `shell.grepHistory` were never
/// selected once in 45 calls, and "i want to run the project test suite now"
/// answered `{"ids":[]}` because no description on the surface named a test
/// suite, a build or a script.
///
/// **What it holds.** Each entry must carry, in the text the selection tier
/// reads, the everyday words for the work it answers. The phrases are the work,
/// never a query: they name the tasks a reader of the tool would bring, so a
/// description rewritten back into implementation terms fails here.
///
/// The gated `AgentSurfaceDiscoveryTests` drives the wording on a live model,
/// and the gated `RetrievalTextSurfaceDiscoveryTests` ranks the held-out
/// queries against it. This suite is the fast guard that the wording is still
/// there at all.
@Suite("SelectionWordingTests")
struct SelectionWordingTests {

    /// One entry of the surface, and the everyday words its selection block
    /// must carry.
    private struct RequiredWording {

        /// The rendered call path of the entry, as `surface.entries` reports it.
        let path: String

        /// The phrases the entry's selection block must hold, each matched
        /// without regard to case.
        let phrases: [String]
    }

    /// Owns the temporary directory this test makes. Thus it goes away when the
    /// test ends, and the directories do not collect in `$TMPDIR` run after run.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test. Thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "selection-wording-tests"

    /// The name of the shell store folder inside the directory of one test.
    private static let shellStoreDirectoryName = ".shell"

    /// The everyday words each entry of the files-and-shell surface must carry
    /// in the text the selection tier reads.
    ///
    /// Read each row as the request a person writes. `shell.run` must name the
    /// test suite, the build and git status; `shell.read` must name what a
    /// command printed and `shell.search` the stored output, because a reader
    /// who wants it otherwise lands on `files.read`; `files.write` must name the whole
    /// content of a file, and `files.edit` must say it changes one file.
    private static let requiredWording = [
        RequiredWording(path: "files.search", phrases: ["name pattern", "lines of the files"]),
        RequiredWording(path: "files.read", phrases: ["whole text of one file", "lines from start to end"]),
        RequiredWording(path: "files.write", phrases: ["whole content", "replaces a file that is there"]),
        RequiredWording(path: "files.edit", phrases: ["change one file", "patch"]),
        RequiredWording(path: "files.list", phrases: ["names in one folder"]),
        RequiredWording(path: "files.trash", phrases: ["Trash", "put it back"]),
        RequiredWording(path: "shell.run", phrases: ["test suite", "build", "script", "git status"]),
        RequiredWording(path: "shell.read", phrases: ["printed", "log"]),
        RequiredWording(path: "shell.search", phrases: ["stored output", "error"]),
    ]

    /// The files-and-shell surface, rendered over a temporary root
    /// this test owns.
    ///
    /// The same mount the gated discovery suites drive, so the text this
    /// suite reads is the text the selection tier reads there.
    ///
    /// - Returns: The rendered surface.
    /// - Throws: When the directory, the store or the surface does not prepare.
    private func makeSurface() throws -> APISurface {
        let root = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        return try MultiTool.Builder(mode: .open)
            .withFiles(root: root, readOnly: false, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .withShell(
                storeDirectory: root.appendingPathComponent(
                    Self.shellStoreDirectoryName, isDirectory: true))
            .buildRegistry()
            .surface
    }

    @Test("every entry of the files-and-shell surface names the work it is for")
    func everyEntryNamesTheWorkItIsFor() throws {
        let surface = try makeSurface()
        for wording in Self.requiredWording {
            let entry = try #require(
                surface.entries.first { $0.path == wording.path },
                "the surface renders no entry at \(wording.path)")
            for phrase in wording.phrases {
                #expect(
                    entry.summaryBlock.localizedCaseInsensitiveContains(phrase),
                    """
                    the selection block of \(wording.path) does not name "\(phrase)", \
                    thus the selection model reads no everyday word for that work
                    """
                )
            }
        }
    }
}
