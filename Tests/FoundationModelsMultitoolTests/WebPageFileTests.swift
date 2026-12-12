// `WebPageFileTests` — a fetch downloads the page to a file of the session, and
// the files tools read that file.
//
// The files capability of the builder accepts the temporary folder of the
// session as an additional root, whatever its `root` is. The folder goes away
// with the session. The snippets of the guide run as they are written.
//
// A `WebStub` answers each request, thus no test uses the network.

import Foundation
@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport
import Testing

/// Tests for the page file, its session folder, and the read of it by the
/// files capability.
@Suite("WebPageFile", .ownsTemporaryDirectories)
struct WebPageFileTests {
    /// The URL of the long page.
    private static let longPageURL = "https://example.com/guide"

    /// The number of lines of the long page.
    private static let lineCount = 100

    /// The text of the long page: one line `line N` for each number.
    private static let longPage = (1...lineCount).map { "line \($0)" }.joined(separator: "\n")

    /// The first line, and the last line, that the window of the read shows.
    private static let window = (first: 10, last: 12)

    /// The prefix of the name of the root folder of a test.
    private static let rootName = "WebPageFile"

    /// A stub that serves the long page as plain text.
    private static func longPageStub() -> WebStub {
        WebStub(routes: [
            longPageURL: WebVerbFixture.textReply(contentType: "text/plain", body: longPage)
        ])
    }

    /// Builds the registry of a session with the web and the files capability.
    ///
    /// - Parameters:
    ///   - stub: The stub that answers each request.
    ///   - root: The root of the files capability.
    ///   - webFirst: `true` to call `withWeb` before `withFiles`.
    /// - Returns: The registry.
    /// - Throws: When the registry does not build.
    private static func registry(over stub: WebStub, root: URL, webFirst: Bool = true) throws -> MultiTool.Registry {
        let builder = MultiTool.Builder(mode: .open)
        if webFirst {
            try builder.withWeb(configuration: .keyless, sessionConfiguration: stub.sessionConfiguration)
            try builder.withFiles(root: root, folderWatch: .none)
        } else {
            try builder.withFiles(root: root, folderWatch: .none)
            try builder.withWeb(configuration: .keyless, sessionConfiguration: stub.sessionConfiguration)
        }
        return try builder.buildRegistry()
    }

    // MARK: - Reading the file

    @Test("tools.files.read reads the path of a fetch with its windows, in a session with either order of calls",
          arguments: [true, false])
    func filesReadReadsTheWindowOfThePage(webFirst: Bool) async throws {
        let stub = Self.longPageStub()
        let root = TestSupport.makeTemporaryDirectory(named: Self.rootName)
        let registry = try Self.registry(over: stub, root: root, webFirst: webFirst)

        let output = try await runSnippet(
            """
            const page = await tools.web.read({ url: \(ToolAPIRenderer.jsStringLiteral(Self.longPageURL)), limit: 20 });
            const window = await tools.files.read({
              path: page.path, start: \(Self.window.first), end: \(Self.window.last), format: "plain" });
            return { lines: window.lines, correction: window.correction ?? null };
            """, over: registry)

        let window = try RunOutput.decoded(PageWindow.self, from: output)
        #expect(window.correction == nil)
        #expect(window.lines == (Self.window.first...Self.window.last).map { "line \($0)" })
        #expect(stub.requestedURLs == [Self.longPageURL])
    }

    @Test("the whole page of a fetch with a limit is in the file that tools.files.read reads")
    func filesReadReadsThePageBeyondTheLimit() async throws {
        let stub = Self.longPageStub()
        let root = TestSupport.makeTemporaryDirectory(named: Self.rootName)
        let registry = try Self.registry(over: stub, root: root)

        let output = try await runSnippet(
            """
            const page = await tools.web.read({ url: \(ToolAPIRenderer.jsStringLiteral(Self.longPageURL)), limit: 20 });
            const window = await tools.files.read({ path: page.path, start: \(Self.lineCount), format: "plain" });
            return { lines: window.lines, correction: window.correction ?? null };
            """, over: registry)

        let window = try RunOutput.decoded(PageWindow.self, from: output)
        #expect(window.lines == ["line \(Self.lineCount)"])
    }

    @Test("a root that is not the folder of the page does not hide the page from the files tools")
    func anotherRootStillReadsThePage() async throws {
        let stub = Self.longPageStub()
        let elsewhere = TestSupport.makeTemporaryDirectory(named: Self.rootName)
            .appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let registry = try Self.registry(over: stub, root: elsewhere)

        let output = try await runSnippet(
            """
            const page = await tools.web.read({ url: \(ToolAPIRenderer.jsStringLiteral(Self.longPageURL)) });
            const whole = await tools.files.read({ path: page.path, format: "plain" });
            return { lines: whole.lines, correction: whole.correction ?? null };
            """, over: registry)

        #expect(try RunOutput.decoded(PageWindow.self, from: output).lines.count == Self.lineCount)
    }

    // MARK: - The end of the session

    /// Fetches the long page in a session of its own, and lets the session end
    /// when the function returns.
    ///
    /// - Returns: The path of the page file, and the folder of the session.
    private static func fetchInASession() async throws -> (path: String, folder: URL) {
        let stub = longPageStub()
        let root = TestSupport.makeTemporaryDirectory(named: rootName)
        let builder = MultiTool.Builder(mode: .open)
        try builder.withWeb(configuration: .keyless, sessionConfiguration: stub.sessionConfiguration)
        try builder.withFiles(root: root, folderWatch: .none)
        let output = try await runSnippet(
            "const page = await tools.web.read({ url: \(ToolAPIRenderer.jsStringLiteral(longPageURL)) }); "
                + "return page.path;",
            over: try builder.buildRegistry())
        return (try RunOutput.decoded(String.self, from: output), builder.webSessionFolder.url)
    }

    @Test("the page file and its folder are removed when the session ends")
    func theFolderGoesWithTheSession() async throws {
        let (path, folder) = try await Self.fetchInASession()

        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test("the page file stays while the session lives")
    func theFileStaysWhileTheSessionLives() async throws {
        let stub = Self.longPageStub()
        let live = WebContext(configuration: .keyless, sessionConfiguration: stub.sessionConfiguration)

        let result = try await WebVerbCall.fetch(Self.longPageURL, context: live)

        #expect(FileManager.default.fileExists(atPath: result.path))
        withExtendedLifetime(live) {}
    }

    @Test("the folder is made at the first download, and a session that downloads nothing leaves none")
    func theFolderIsMadeAtTheFirstDownload() async throws {
        let folder = WebSessionFolder()
        #expect(!FileManager.default.fileExists(atPath: folder.url.path))
        let stub = Self.longPageStub()
        let context = WebContext(
            configuration: .keyless, sessionConfiguration: stub.sessionConfiguration, sessionFolder: folder)

        _ = try await WebVerbCall.fetch(Self.longPageURL, context: context)

        #expect(FileManager.default.fileExists(atPath: folder.url.path))
    }

    @Test("two sessions have two folders")
    func twoSessionsHaveTwoFolders() {
        #expect(WebSessionFolder().url != WebSessionFolder().url)
    }

    // MARK: - The snippets of the guide

    /// The `js` blocks of the section Web of `docs/GUIDE.md`.
    ///
    /// - Returns: The code of each block, in order.
    private static func guideSnippets() throws -> [String] {
        let guide = try RepositoryFile.read(relativePath: "docs/GUIDE.md")
        let section = try #require(guide.components(separatedBy: "\n### ").first { $0.hasPrefix("Web\n") })
        return section.matches(of: /```js\n([\s\S]*?)```/).map { String($0.output.1) }
    }

    @Test("the guide has the search-then-fetch snippet and the snippet that reads more from the file")
    func guideHasTwoSnippets() throws {
        #expect(try Self.guideSnippets().count == 2)
    }

    @Test("the search-then-fetch snippet of the guide returns the path of each page, and each path is a file")
    func guideSearchThenFetchSnippetRuns() async throws {
        let pages = WebRunPage.pages(count: 3)
        var routes = Dictionary(uniqueKeysWithValues: pages.map { ($0.url, $0.reply) })
        routes[try WebRun.searchURL(count: 3)] = WebRun.searchReply(hitting: pages.map(\.url))
        let run = try WebRun(routes: routes)

        let output = try await run.runSnippet(try #require(Self.guideSnippets().first))

        let heads = try RunOutput.decoded([WebPageHead].self, from: output)
        #expect(heads.map(\.title) == pages.map(\.title))
        #expect(heads.allSatisfy { $0.path.map(FileManager.default.fileExists(atPath:)) == true })
        #expect(heads.map(\.head) == pages.map { String($0.markdown.prefix(400)) })
    }

    @Test("the snippet of the guide that reads more reads the window of the file")
    func guideReadMoreSnippetRuns() async throws {
        let stub = WebStub(routes: [
            "https://example.com/guide": WebVerbFixture.textReply(contentType: "text/plain", body: Self.longPage)
        ])
        let root = TestSupport.makeTemporaryDirectory(named: Self.rootName)
        let registry = try Self.registry(over: stub, root: root)

        let output = try await runSnippet(try #require(Self.guideSnippets().last), over: registry)

        let window = try RunOutput.decoded(PageWindow.self, from: output)
        #expect(window.correction == nil)
        #expect(window.lines.isEmpty == false)
    }
}

/// The part of the answer of `tools.files.read` that the snippets return.
private struct PageWindow: Decodable {
    /// The lines of the window.
    let lines: [String]

    /// Why the read gave no lines, or `nil`.
    let correction: String?
}
