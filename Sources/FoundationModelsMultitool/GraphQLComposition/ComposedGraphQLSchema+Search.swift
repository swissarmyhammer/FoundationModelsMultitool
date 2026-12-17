// The fan-out of the unified search (the coordinator, DECISIONS 2026-12-08
// 11:08; Extras SHARED-SURFACES, "The unified search").
//
// - The root checks the arguments one time: the page size, the cursor, the
//   parse of the query, and a query that asks for the Trash. A refusal is the
//   whole response, and no group runs.
// - The root then runs the standard `search` of each group AT THE SAME TIME.
//   Each one is ONE call on this composed schema, with the viewer, the
//   session and the gate of the call. So each section gets the scope check as
//   any call does. A refusal of the scope check for one group goes in the
//   error of its section. After a
//   close of the schema, each section gets ENDPOINT_CLOSED, as each group
//   selection of the call does.
// - The sections come in the order of the names of the groups, then the
//   sections of the unknown nouns, sorted. A noun with no row and no error has
//   no section.
// - The warnings, the notices and the other `extensions` keys of the search
//   of each group go into the response under the response key of the
//   selection of `search`.
// - The folder and the trashed flag of the root go to each group whose search
//   field takes them. A group that refuses one, for example a folder that is
//   not absolute, gives its error in its section.
// - A group whose search page has `rowHits` gives the hits of each row
//   (`UnifiedSearchHits.swift`).

import Foundation
import FoundationModelsExtras
import GraphQL

/// What the fan-out of one call reads: the viewer, the session and the gate of the call.
struct UnifiedSearchCall: Sendable {
    /// The client of the call, or `nil` for a model.
    let viewer: GraphQLViewer?

    /// The session of the call, or `nil`.
    let session: String?

    /// The gate of the call.
    let gate: ComposedGraphQLGate
}

/// What one selection of the root field `search` gave: the result, and the warnings, the notices and the other
/// `extensions` keys of the searches of its groups.
struct UnifiedSearchOutcome: Sendable {
    /// The result of the selection.
    let result: UnifiedSearchResult

    /// The warnings of the searches of the groups, each message after the name of its group.
    let warnings: [ResponseWarning]

    /// The notices of the searches of the groups for the person, each in the path of the root field `search`:
    /// `query.search`, also under an alias, as the path of a group selection names the group and not its alias.
    let notices: [PersonNotice]

    /// The other `extensions` keys of the search of each group, by the name of the group. The response gives them
    /// under `extensions.groups.<response key of search>.<group>`.
    let extensions: [String: Map]
}

/// What the search of one group gave.
private struct UnifiedSearchSectionRun: Sendable {
    /// The name of the group.
    let group: String

    /// The section, with its rows or its error.
    let section: UnifiedSearchSection

    /// The filter keys that the group does not know, or `nil` when its search failed.
    let unknownKeys: Set<String>?

    /// The warnings of the search.
    let warnings: [ResponseWarning]

    /// The notices of the search, each in the path of the search of the group.
    let notices: [PersonNotice]

    /// The other `extensions` keys of the search of the group, or `nil` when it has none.
    let extensions: Map?

    /// `true` when the section has a row or an error.
    var isShown: Bool {
        !section.rows.isEmpty || section.error != nil
    }
}

/// The `data` of the search document of one group: the page of the search under the group. The group and the page
/// can each be null, for example when a package search field that can be null fails.
private struct UnifiedSearchSectionData: Decodable {
    /// The page of the search of the group, by the name of the group, then by the name of the search field.
    let data: [String: [String: UnifiedSearchPageData?]?]?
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

    /// The hits of each row of ``rows``, in the order of the rows, or `nil` for a group that gives no hits.
    let rowHits: [UnifiedSearchRowHits]?

    /// The rows of the root field: each row with its hits. A row has no hit when the group gives no hits, or when
    /// the page does not have one `rowHits` for each row.
    var rootRows: [UnifiedSearchRow] {
        guard let rowHits, rowHits.count == rows.count else {
            return rows.map { row in UnifiedSearchRow(row: row, hits: .none) }
        }
        return zip(rows, rowHits).map { row, hits in UnifiedSearchRow(row: row, hits: hits) }
    }
}

extension ComposedGraphQLSchema {
    /// The message of a section whose search gave a response that the fan-out cannot read. The log has the cause.
    private static let unreadableSectionMessage = "The search of this noun gave a response that cannot be read."

    /// Runs each selection of the root field `search` of a call, in the order of the document.
    ///
    /// - Parameters:
    ///   - requests: The selections, in the order of the document.
    ///   - call: The viewer, the session and the gate of the call.
    /// - Returns: The outcome of each selection, by its response key.
    /// - Throws: The first ``UnifiedSearchRefusal`` of a selection. Then no group runs for a later selection.
    func searchOutcomes(
        of requests: [UnifiedSearchRequest], in call: UnifiedSearchCall
    ) async throws(UnifiedSearchRefusal) -> [String: UnifiedSearchOutcome] {
        var outcomes: [String: UnifiedSearchOutcome] = [:]
        for request in requests {
            outcomes[request.responseKey] = try await searchOutcome(of: request, in: call)
        }
        return outcomes
    }

    /// Runs one selection of the root field `search`: the root checks, then the search of each group at the same
    /// time.
    ///
    /// - Parameters:
    ///   - request: The selection.
    ///   - call: The viewer, the session and the gate of the call.
    /// - Returns: The outcome.
    /// - Throws: ``UnifiedSearchRefusal`` for a refusal of the root.
    private func searchOutcome(
        of request: UnifiedSearchRequest, in call: UnifiedSearchCall
    ) async throws(UnifiedSearchRefusal) -> UnifiedSearchOutcome {
        let query = try request.checked()
        let targets = request.targets(
            in: unifiedSearch.groups, session: call.session, sessionGroups: call.gate.sessionGroups)
        if query.asksForTrash {
            throw .trash(groups: targets.groups.map(\.name))
        }
        let runs = await withTaskGroup(of: (Int, UnifiedSearchSectionRun).self) { tasks in
            for (index, group) in targets.groups.enumerated() {
                tasks.addTask { (index, await sectionRun(of: group, for: request, in: call)) }
            }
            return await tasks.reduce(into: []) { runs, run in runs.append(run) }
                .sorted { first, second in first.0 < second.0 }.map(\.1)
        }
        let known = runs.compactMap(\.unknownKeys)
        let unknownKeys = known.first.map { first in known.reduce(first) { all, keys in all.intersection(keys) } }
        let noticePath = OperationType.query.rawValue + "." + ComposedUnifiedSearch.fieldName
        return UnifiedSearchOutcome(
            result: UnifiedSearchResult(
                sections: runs.filter(\.isShown).map(\.section)
                    + targets.unknownNouns.map { noun in unknownNounSection(noun, in: call) },
                unknownKeys: (unknownKeys ?? []).sorted()),
            warnings: runs.flatMap(\.warnings),
            notices: runs.flatMap(\.notices).map { notice in notice.inGroup(noticePath) },
            extensions: Dictionary(
                runs.compactMap { run in run.extensions.map { extensions in (run.group, extensions) } }
            ) { first, _ in first })
    }

    /// Runs the standard `search` of one group as one call on this schema, and gives its section.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - request: The selection of the root field.
    ///   - call: The viewer, the session and the gate of the call.
    /// - Returns: The section and what else the search gave.
    private func sectionRun(
        of group: UnifiedSearchGroup, for request: UnifiedSearchRequest, in call: UnifiedSearchCall
    ) async -> UnifiedSearchSectionRun {
        do {
            let json = try await execute(
                query: sectionDocument(of: group), variables: request.variables(for: group), operationName: nil,
                viewer: call.viewer, session: call.session, gate: call.gate, formattedWith: [])
            return try Self.sectionRun(of: group, json: json)
        } catch {
            let message = "The search of the group \(group.name) gave a response that cannot be read: \(error)"
            MultitoolTelemetry.logger.error("\(message)")
            assertionFailure(message)
            return Self.failedRun(
                of: group,
                error: Self.sectionError(
                    of: GraphQLToolkitError.internalFailure(detail: Self.unreadableSectionMessage)))
        }
    }

    /// Gives the search document of one group: its standard `search` field, with the variables of the request that
    /// the field takes, and the fields that the unified search reads. The page of a group that gives hits also has
    /// the hits of each row.
    ///
    /// - Parameter group: The group.
    /// - Returns: The document.
    private func sectionDocument(of group: UnifiedSearchGroup) -> String {
        let optional = ComposedUnifiedSearch.optionalVariableTypes.filter { name, _ in
            group.optionalArguments.contains(name)
        }
        let variables = ComposedUnifiedSearch.variableTypes.merging(optional) { required, _ in required }
            .sorted { first, second in first.key < second.key }
        let declarations = variables.map { name, type in "$\(name): \(type)" }.joined(separator: ", ")
        let arguments = variables.map { name, _ in "\(name): $\(name)" }.joined(separator: ", ")
        let rows = GraphQLPage.rowsField + " { " + unifiedSearch.rowFields.joined(separator: " ") + " }"
        let hits = group.givesHits ? [UnifiedSearchHits.pageSelection] : []
        let page = ([rows, GraphQLPage.nextCursorField, GraphQLPage.totalField, GraphQLPage.unknownKeysField] + hits)
            .joined(separator: " ")
        return "query(\(declarations)) { \(group.name) { "
            + "\(GraphQLCatalogGroup.Standard.search)(\(arguments)) { \(page) } } }"
    }

    /// Reads the response of the search document of one group. The errors of the response come first: the page is
    /// read only when the response has no error.
    ///
    /// - Parameters:
    ///   - group: The group.
    ///   - json: The response.
    /// - Returns: The section: its rows, or the first error of the response.
    /// - Throws: An error of the JSON decoder.
    private static func sectionRun(of group: UnifiedSearchGroup, json: String) throws -> UnifiedSearchSectionRun {
        let response = try PackageResponse(json: json)
        let extensions = PackageResponse.groupKeys(of: group.name, in: response.extensions)
        let missing = sectionError(of: GroupDataMissing(group: group.name, responseKey: group.name))
        if let error = response.errors.first {
            return failedRun(
                of: group,
                error: SectionError(code: PackageResponse.code(of: error) ?? missing.code, message: error.message),
                warnings: response.warnings, notices: response.notices, extensions: extensions)
        }
        let data = try JSONDecoder().decode(UnifiedSearchSectionData.self, from: Data(json.utf8))
        let groupData = data.data?[group.name] ?? nil
        guard let page = groupData?[GraphQLCatalogGroup.Standard.search] ?? nil else {
            return failedRun(
                of: group, error: missing, warnings: response.warnings, notices: response.notices,
                extensions: extensions)
        }
        return UnifiedSearchSectionRun(
            group: group.name,
            section: UnifiedSearchSection(
                noun: group.noun, rows: page.rootRows, nextCursor: page.nextCursor, total: page.total),
            unknownKeys: Set(page.unknownKeys), warnings: response.warnings, notices: response.notices,
            extensions: extensions)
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
    ///   - warnings: The warnings of the search. The default has none.
    ///   - notices: The notices of the search. The default has none.
    ///   - extensions: The other `extensions` keys of the search. The default has none.
    /// - Returns: The run.
    private static func failedRun(
        of group: UnifiedSearchGroup, error: SectionError, warnings: [ResponseWarning] = [],
        notices: [PersonNotice] = [], extensions: Map? = nil
    ) -> UnifiedSearchSectionRun {
        UnifiedSearchSectionRun(
            group: group.name, section: UnifiedSearchSection(noun: group.noun, rows: [], error: error),
            unknownKeys: nil,
            warnings: warnings, notices: notices, extensions: extensions)
    }

    /// Gives the section of a noun that the caller names and that no search group has. Its message names the nouns
    /// of the search groups that the session of the call has.
    ///
    /// - Parameters:
    ///   - noun: The noun.
    ///   - call: The session and the gate of the call.
    /// - Returns: The section, with the error ``ComposedUnifiedSearch/unknownNounCode`` and no row.
    private func unknownNounSection(_ noun: String, in call: UnifiedSearchCall) -> UnifiedSearchSection {
        let nouns = unifiedSearch.groups
            .filter { group in group.isInSession(call.session, sessionGroups: call.gate.sessionGroups) }
            .map(\.noun)
        let known =
            nouns.isEmpty
            ? "This session has no noun to search." : "The nouns to search are: \(nouns.joined(separator: ", "))."
        return UnifiedSearchSection(
            noun: noun, rows: [],
            error: SectionError(
                code: ComposedUnifiedSearch.unknownNounCode, message: "The search has no noun \(noun). \(known)"))
    }
}
