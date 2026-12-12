// `WebVerbFixture+WebTool` — the calls of the `web` operation tool over the
// stub context of a `WebVerbFixture`.
//
// Each call goes through `WebTool.call(arguments:)` with an `op` payload, as
// a model calls a direct noun tool. The answer is the JSON text of a page,
// and the fixture reads it back into the `@Generable` type of the page.

import Foundation
import FoundationModels
@testable import FoundationModelsMultitool
import Testing

extension WebVerbFixture {
    /// The `web` operation tool over the context of the fixture.
    ///
    /// - Returns: The tool.
    /// - Throws: When the schema of the operations does not fuse.
    func webTool() throws -> WebTool {
        try WebTool(context: context)
    }

    /// Calls one operation of the `web` tool.
    ///
    /// - Parameters:
    ///   - op: The op string, for example `search web`.
    ///   - fields: The fields of the call.
    /// - Returns: The answer of the tool.
    /// - Throws: What the tool throws.
    func callWeb(_ op: String, _ fields: [(String, any ConvertibleToGeneratedContent)] = []) async throws -> String {
        try await webTool().call(arguments: SessionsToolFixtures.payload(op, fields))
    }

    /// Calls `search web` and reads the page of its answer.
    ///
    /// - Parameters:
    ///   - fields: The fields of the call. The default is the query of the
    ///     fixture with no other field.
    ///   - op: The op string. The default is `search web`.
    /// - Returns: The page.
    /// - Throws: What the tool throws, or when the answer is not a page.
    func searchWeb(
        _ fields: [(String, any ConvertibleToGeneratedContent)] = [("query", WebVerbFixture.query)],
        op: String = "search web"
    ) async throws -> WebSearchPage {
        try WebSearchPage(GeneratedContent(json: try await callWeb(op, fields)))
    }

    /// Calls `read web` and reads the result of its answer.
    ///
    /// - Parameters:
    ///   - fields: The fields of the call. The default is the page URL of the
    ///     fixture with no other field.
    ///   - op: The op string. The default is `read web`.
    /// - Returns: The result.
    /// - Throws: What the tool throws, or when the answer is not a result.
    func readWeb(
        _ fields: [(String, any ConvertibleToGeneratedContent)] = [("url", WebVerbFixture.pageURL)],
        op: String = "read web"
    ) async throws -> FetchResult {
        try FetchResult(GeneratedContent(json: try await callWeb(op, fields)))
    }
}
