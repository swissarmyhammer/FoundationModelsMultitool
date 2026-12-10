// The fan-out of the unified search (the coordinator, DECISIONS 2026-12-08
// 11:08; Extras SHARED-SURFACES, "The unified search").
//
// - The root checks the arguments one time: the page size, the cursor, the
//   parse of the query, and a query that asks for the Trash. A refusal is the
//   whole response, and no group runs.
// - The root then runs the standard `search` of each group AT THE SAME TIME.
//   Each one is ONE call on this composed schema, with the viewer, the
//   session and the gate of the call. So each section gets the door check of
//   a secret value, the scope check, the gate and the folder hook as any
//   call does, and a denial of one group goes in the error of its section.
// - The sections come in the order of the names of the groups, then the
//   sections of the unknown nouns, sorted. A noun with no row and no error has
//   no section.

import Foundation
import FoundationModelsExtras
import GraphQL

/// What one selection of the root field `search` gave: the result, and the warnings and the notices of the calls of
/// its groups.
struct UnifiedSearchOutcome: Sendable {
    /// The result of the selection.
    let result: FoundationModelsExtras.SearchResult

    /// The warnings of the calls of the groups, each message after the name of its group.
    let warnings: [ResponseWarning]

    /// The notices of the calls of the groups for the person, each with the path of its selection.
    let notices: [PersonNotice]
}

/// What the call of the search of one group gave.
private struct UnifiedSearchSectionRun: Sendable {
    /// The section, with its rows or its error.
    let section: SearchSection

    /// The filter keys that the group does not know, or `nil` when its search failed.
    let unknownKeys: Set<String>?

    /// The warnings of the call.
    let warnings: [ResponseWarning]

    /// The notices of the call.
    let notices: [PersonNotice]

    /// `true` when the section has a row or an error.
    var isShown: Bool {
        !section.rows.isEmpty || section.error != nil
    }
}

/// The `data` of the search document of one group: the page of the search under the group.
private struct UnifiedSearchSectionData: Decodable {
    /// The page of the search of the group, by the name of the group, then by the name of the search field.
    let data: [String: [String: UnifiedSearchPageData]?]?
}

/// The page of the search of one group, with the fields that the unified search reads.
private struct UnifiedSearchPageData: Decodable {
    /// The rows of the page.
    let rows: [SearchRow]

    /// The cursor of the next rows, or `nil`.
    let nextCursor: String?

    /// The count of the rows that match, or `nil`.
    let total: Int?

    /// The filter keys that no item has.
    let unknownKeys: [String]
}

extension ComposedGraphQLSchema {
    /// Runs each selection of the root field `search` of a call, in the order of the document.
    ///
    /// - Parameters:
    ///   - requests: The selections, in the order of the document.
    ///   - viewer: The client of the call, or `nil` for a model.
    ///   - session: The session of the call, or `nil`.
    ///   - gate: The gate of the call.
    /// - Returns: The outcome of each selection, by its response key.
    /// - Throws: The first ``UnifiedSearchRefusal`` of a selection. Then no group runs for a later selection.
    func searchOutcomes(
        of requests: [UnifiedSearchRequest], viewer: GraphQLViewer?, session: String?, gate: ComposedGraphQLGate
    ) async throws(UnifiedSearchRefusal) -> [String: UnifiedSearchOutcome] {
        var outcomes: [String: UnifiedSearchOutcome] = [:]
        for request in requests {
            outcomes[request.responseKey] = try await searchOutcome(
                of: request, viewer: viewer, session: session, gate: gate)
        }
        return outcomes
    }

    /// Runs one selection of the root field `search`: the root checks, then the search of each group at the same
    /// time.
    ///
    /// - Parameters:
    ///   - request: The selection.
    ///   - viewer: The client of the call, or `nil` for a model.
    ///   - session: The session of the call, or `nil`.
    ///   - gate: The gate of the call.
    /// - Returns: The outcome.
    /// - Throws: ``UnifiedSearchRefusal`` for a refusal of the root.
    private func searchOutcome(
        of request: UnifiedSearchRequest, viewer: GraphQLViewer?, session: String?, gate: ComposedGraphQLGate
    ) async throws(UnifiedSearchRefusal) -> UnifiedSearchOutcome {
        let query = try request.checked()
        let targets = request.targets(in: unifiedSearch.groups, session: session, sessionGroups: gate.sessionGroups)
        if query.asksForTrash {
            throw .trash(plurals: targets.groups.map(\.plural))
        }
        let runs = await withTaskGroup(of: (Int, UnifiedSearchSectionRun).self) { tasks in
            for (index, group) in targets.groups.enumerated() {
                tasks.addTask {
                    (index, await sectionRun(of: group, for: request, viewer: viewer, session: session, gate: gate))
                }
            }
            var runs: [(Int, UnifiedSearchSectionRun)] = []
            for await run in tasks {
                runs.append(run)
            }
            return runs.sorted { first, second in first.0 < second.0 }.map(\.1)
        }
        let known = runs.compactMap(\.unknownKeys)
        let unknownKeys = known.first.map { first in known.reduce(first) { all, keys in all.intersection(keys) } }
        return UnifiedSearchOutcome(
            result: FoundationModelsExtras.SearchResult(
                sections: runs.filter(\.isShown).map(\.section)
                    + targets.unknownNouns.map { noun in unknownNounSection(noun) },
                unknownKeys: (unknownKeys ?? []).sorted()),
            warnings: runs.flatMap(\.warnings), notices: runs.flatMap(\.notices))
    }

    /// Runs the standard `search` of one group as one call on this schema, and gives its section.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - request: The selection of the root field.
    ///   - viewer: The client of the call, or `nil` for a model.
    ///   - session: The session of the call, or `nil`.
    ///   - gate: The gate of the call.
    /// - Returns: The section and what else the call gave.
    private func sectionRun(
        of group: UnifiedSearchGroup, for request: UnifiedSearchRequest, viewer: GraphQLViewer?, session: String?,
        gate: ComposedGraphQLGate
    ) async -> UnifiedSearchSectionRun {
        do {
            let json = try await execute(
                query: sectionDocument(of: group), variables: request.variables, viewer: viewer, session: session,
                gate: gate)
            return try Self.sectionRun(of: group, json: json)
        } catch {
            return Self.failedRun(
                of: group, error: Self.sectionError(of: GraphQLToolkitError.internalFailure(detail: "\(error)")))
        }
    }

    /// Gives the search document of one group: its standard `search` field, with the variables of the request, and
    /// the fields that the unified search reads.
    ///
    /// - Parameter group: The group.
    /// - Returns: The document.
    private func sectionDocument(of group: UnifiedSearchGroup) -> String {
        let query = ComposedUnifiedSearch.queryArgument
        let first = GraphQLPage.firstArgument
        let after = GraphQLPage.afterArgument
        let rows = GraphQLPage.rowsField + " { " + unifiedSearch.rowFields.joined(separator: " ") + " }"
        let page = [rows, GraphQLPage.nextCursorField, GraphQLPage.totalField, GraphQLPage.unknownKeysField]
            .joined(separator: " ")
        return "query($\(query): String!, $\(first): Int, $\(after): String) { \(group.name) { "
            + "\(GraphQLCatalogGroup.Standard.search)(\(query): $\(query), \(first): $\(first), \(after): $\(after)) "
            + "{ \(page) } } }"
    }

    /// Reads the response of the search document of one group.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - json: The response.
    /// - Returns: The section: its rows, or the first error of the response.
    /// - Throws: An error of the JSON decoder.
    private static func sectionRun(of group: UnifiedSearchGroup, json: String) throws -> UnifiedSearchSectionRun {
        let response = try PackageResponse(json: json)
        let data = try JSONDecoder().decode(UnifiedSearchSectionData.self, from: Data(json.utf8))
        let page = data.data?[group.name]??[GraphQLCatalogGroup.Standard.search]
        guard response.errors.isEmpty, let page else {
            let missing = sectionError(of: GroupDataMissing(group: group.name, responseKey: group.name))
            let error = response.errors.first.map { error in
                SectionError(code: PackageResponse.code(of: error) ?? missing.code, message: error.message)
            }
            return failedRun(
                of: group, error: error ?? missing, warnings: response.warnings, notices: response.notices)
        }
        return UnifiedSearchSectionRun(
            section: SearchSection(
                noun: group.noun, rows: page.rows, nextCursor: page.nextCursor, total: page.total),
            unknownKeys: Set(page.unknownKeys), warnings: response.warnings, notices: response.notices)
    }

    /// Gives the error of a section for a coded error.
    ///
    /// - Parameter error: The error.
    /// - Returns: The code and the message of the error.
    private static func sectionError(of error: any CodedError) -> SectionError {
        SectionError(code: error.code, message: error.message)
    }

    /// Gives the run of a group whose search failed: its section has the error and no row.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - error: The error of the section.
    ///   - warnings: The warnings of the call. The default has none.
    ///   - notices: The notices of the call. The default has none.
    /// - Returns: The run.
    private static func failedRun(
        of group: UnifiedSearchGroup, error: SectionError, warnings: [ResponseWarning] = [],
        notices: [PersonNotice] = []
    ) -> UnifiedSearchSectionRun {
        UnifiedSearchSectionRun(
            section: SearchSection(noun: group.noun, rows: [], error: error), unknownKeys: nil, warnings: warnings,
            notices: notices)
    }

    /// Gives the section of a noun that the caller names and that no search group has.
    ///
    /// - Parameter noun: The noun.
    /// - Returns: The section, with the error ``ComposedUnifiedSearch/unknownNounCode`` and no row.
    private func unknownNounSection(_ noun: String) -> SearchSection {
        let nouns = unifiedSearch.groups.map(\.noun)
        let known = nouns.isEmpty ? "The search has no noun now." : "Its nouns are: \(nouns.joined(separator: ", "))."
        return SearchSection(
            noun: noun, rows: [],
            error: SectionError(
                code: ComposedUnifiedSearch.unknownNounCode, message: "The search has no noun \(noun). \(known)"))
    }
}
