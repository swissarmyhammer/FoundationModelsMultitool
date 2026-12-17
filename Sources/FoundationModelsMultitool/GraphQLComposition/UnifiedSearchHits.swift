// The hits of the unified search: the matches INSIDE the item of a row, for example the messages of a session that
// match, each with the entry that a client scrolls to.
//
// - The shared `SearchRow` of Extras has no hit. So the root field `search` gives its own types:
//   `UnifiedSearchResult`, `UnifiedSearchSection` and `UnifiedSearchRow`. Each one has each field of its shared type
//   (`SearchResult`, `SearchSection`, `SearchRow`), with the same name, type and text, and the row also has
//   `hitCount` and `hits`. The composer makes them from the SDL of Extras, so a new field of a shared type is also a
//   field of the root type.
// - A group gives hits through its search page, as it gives rows: the page has `rowHits: [SearchRowHits!]!`, one for
//   each row, in the order of `rows`. The types `SearchRowHits`, `SearchHit` and `SearchHitRange` are the types of
//   this file. A package gives the same SDL (``ComposedUnifiedSearch/hitTypeDefinitions()``), and the composer
//   merges them, as it merges the shared types of Extras.
// - The row of a group with no `rowHits` has `hitCount` 0 and no hit.

import Foundation
import FoundationModelsExtras
import GraphQL
import Graphiti

// MARK: - The values

/// The place of one matched word in the snippet of a hit, in characters.
struct UnifiedSearchHitRange: Codable, Sendable, Hashable {
    /// The offset of the first matched character.
    let start: Int

    /// The offset after the last matched character.
    let end: Int
}

/// One hit of a row of the unified search: one match inside the item.
struct UnifiedSearchHit: Codable, Sendable, Hashable {
    /// The id of the part of the item that holds the match, for example the entry id of a message of a session, or
    /// `nil` when the match is in no part with an id.
    let entryId: String?

    /// The kind of the matched part, for example `AGENT`.
    let kind: String

    /// The author of the matched part, or `nil`.
    let author: String?

    /// The time of the matched part as RFC 3339 text, or `nil`.
    let at: String?

    /// The text around the matched words.
    let snippet: String

    /// The place of each matched word in ``snippet``.
    let ranges: [UnifiedSearchHitRange]

    /// The matched words.
    let terms: [String]
}

/// The hits of one row of a search page: the count of the hits of the item, and the hits that the page gives.
struct UnifiedSearchRowHits: Codable, Sendable, Hashable {
    /// The hits of a row of a group that gives no hits.
    static let none = UnifiedSearchRowHits(hitCount: 0, hits: [])

    /// The number of the hits of the item. It can be more than ``hits``.
    let hitCount: Int

    /// The hits, the best one first.
    let hits: [UnifiedSearchHit]
}

/// One row of the root field `search`: the shared row of the group, and the hits of its item.
struct UnifiedSearchRow: Encodable, Sendable, Hashable {
    /// The shared row, as the search of the group gave it.
    let row: SearchRow

    /// The hits of the item.
    let hits: UnifiedSearchRowHits

    /// Encodes the fields of the shared row and of the hits into one object.
    ///
    /// - Parameter encoder: The encoder that gets the object.
    /// - Throws: An error of the encoder.
    func encode(to encoder: any Encoder) throws {
        try row.encode(to: encoder)
        try hits.encode(to: encoder)
    }
}

/// One section of the root field `search`: the rows of one noun. It has the fields of the shared `SearchSection`.
struct UnifiedSearchSection: Encodable, Sendable, Hashable {
    /// The noun of the section, for example `session`.
    let noun: String

    /// The rows of the section, in the order of the search of the noun.
    let rows: [UnifiedSearchRow]

    /// The cursor of the next rows of the noun, or `nil` when no more rows follow.
    var nextCursor: String?

    /// The number of the rows of the noun that match, or `nil` when the search of the noun does not count them.
    var total: Int?

    /// The error of the search of the noun, or `nil` when the search did not fail.
    var error: SectionError?
}

/// The result of the root field `search`. It has the fields of the shared `SearchResult`.
struct UnifiedSearchResult: Encodable, Sendable, Hashable {
    /// The result of a planning run, in which no group runs.
    static let empty = UnifiedSearchResult(sections: [], unknownKeys: [])

    /// The sections, in the fixed order of the groups.
    let sections: [UnifiedSearchSection]

    /// The filter keys that no section knows, sorted.
    let unknownKeys: [String]
}

// MARK: - The types in SDL

/// One field of a type of this file: its name, its type in SDL and its text.
struct UnifiedSearchFieldShape: Sendable {
    /// The name of the field.
    let name: String

    /// The type of the field, as SDL.
    let type: String

    /// The text of the field.
    let text: String

    /// The SDL of the field, with its text.
    var definition: String {
        ComposedGraphQLSDL.quoted(text) + " " + name + ": " + type
    }
}

/// One object type of this file: its name, its text and its fields.
struct UnifiedSearchTypeShape: Sendable {
    /// The name of the type.
    let name: String

    /// The text of the type.
    let text: String

    /// The fields of the type, in the order of the SDL.
    let fields: [UnifiedSearchFieldShape]

    /// The SDL of the type, with the text of the type and of each field.
    var definition: String {
        ComposedGraphQLSDL.quoted(text) + " type " + name + " { "
            + fields.map(\.definition).joined(separator: " ") + " }"
    }
}

/// The hit types of the unified search, and the two hit fields of a row of the root field `search`.
enum UnifiedSearchHits {
    /// The field `start` of `SearchHitRange`.
    static let rangeStart = UnifiedSearchFieldShape(
        name: "start", type: "Int!", text: "The character offset of the first matched character.")

    /// The field `end` of `SearchHitRange`.
    static let rangeEnd = UnifiedSearchFieldShape(
        name: "end", type: "Int!", text: "The character offset after the last matched character.")

    /// The type `SearchHitRange`.
    static let range = UnifiedSearchTypeShape(
        name: "SearchHitRange", text: "The character offsets of one matched word in the snippet of a hit.",
        fields: [rangeStart, rangeEnd])

    /// The field `entryId` of `SearchHit`.
    static let entryId = UnifiedSearchFieldShape(
        name: "entryId", type: "String",
        text: "The id of the part of the item that holds the match, to scroll to it: for a session, the entry id of "
            + "the message, the same text as entryId of the message. Null when the match is in the facts of the item "
            + "and in no part, or when the part has no id.")

    /// The field `kind` of `SearchHit`.
    static let kind = UnifiedSearchFieldShape(
        name: "kind", type: "String!",
        text: "The kind of the matched part, in UPPER_SNAKE: for a session, a value of SessionSearchHitKind, for "
            + "example AGENT.")

    /// The field `author` of `SearchHit`.
    static let author = UnifiedSearchFieldShape(name: "author", type: "String", text: "The author of the matched part, or null.")

    /// The field `at` of `SearchHit`.
    static let at = UnifiedSearchFieldShape(
        name: "at", type: "String",
        text: "The time of the matched part, or null: RFC 3339 text in UTC with milliseconds.")

    /// The field `snippet` of `SearchHit`.
    static let snippet = UnifiedSearchFieldShape(name: "snippet", type: "String!", text: "The text around the matched words.")

    /// The field `ranges` of `SearchHit`.
    static let ranges = UnifiedSearchFieldShape(
        name: "ranges", type: "[\(range.name)!]!",
        text: "The matched words in the snippet. Empty for a match by meaning only.")

    /// The field `terms` of `SearchHit`.
    static let terms = UnifiedSearchFieldShape(
        name: "terms", type: "[String!]!",
        text: "The matched words, for the marks in the item. Empty for a match by meaning only.")

    /// The type `SearchHit`.
    static let hit = UnifiedSearchTypeShape(
        name: "SearchHit", text: "One hit of a row of the unified search: one match inside the item of the row.",
        fields: [entryId, kind, author, at, snippet, ranges, terms])

    /// The field `hitCount`, of `SearchRowHits` and of a row of the root field `search`.
    static let hitCount = UnifiedSearchFieldShape(
        name: "hitCount", type: "Int!",
        text: "The number of the hits of the item. It can be more than the hits given. 0 for a noun whose search "
            + "gives no hits.")

    /// The field `hits`, of `SearchRowHits` and of a row of the root field `search`.
    static let hits = UnifiedSearchFieldShape(
        name: "hits", type: "[\(hit.name)!]!",
        text: "The hits of the item, the best one first: for a session, the messages that match. Empty for a noun "
            + "whose search gives no hits.")

    /// The type `SearchRowHits`.
    static let rowHits = UnifiedSearchTypeShape(
        name: "SearchRowHits", text: "The hits of one row of a search page.", fields: [hitCount, hits])

    /// The field `rowHits` of the search page of a group that gives hits.
    static let pageField = UnifiedSearchFieldShape(
        name: "rowHits", type: "[\(rowHits.name)!]!",
        text: "The hits of each row of rows, in the order of rows, for the rows of the root search.")

    /// The hit types, in their order in the SDL.
    static let types = [range, hit, rowHits]

    /// The selection of ``pageField`` in the search document of a group: each field of each hit type.
    static let pageSelection: String = {
        let rangeFields = range.fields.map(\.name).joined(separator: " ")
        let hitFields = hit.fields.map { field in
            field.name == ranges.name ? "\(field.name) { \(rangeFields) }" : field.name
        }
        return "\(pageField.name) { \(hitCount.name) \(hits.name) { \(hitFields.joined(separator: " ")) } }"
    }()
}

extension ComposedUnifiedSearch {
    /// The name of the row type of the root field: `UnifiedSearchRow`.
    static let rootRowTypeName = "UnifiedSearchRow"

    /// The name of the root type of each shared type of ``GraphQLUnifiedSearch`` that the root field gives with the
    /// hits. `SectionError` has no hit below it, so the root field gives the shared type itself.
    static let rootTypeNames = [
        "SearchResult": resultTypeName, "SearchSection": "UnifiedSearchSection", rowTypeName: rootRowTypeName,
    ]

    /// Gives the SDL of the hit types `SearchHitRange`, `SearchHit` and `SearchRowHits`. A package whose search page
    /// has `rowHits: [SearchRowHits!]!` gives this same text, so that the composer merges the types, and the rows of
    /// its noun in the root field `search` have their hits.
    ///
    /// - Returns: The SDL of the three types, with the text of each type and field.
    public static func hitTypeDefinitions() -> String {
        UnifiedSearchHits.types.map(\.definition).joined(separator: "\n")
    }

    /// Gives the type definitions of the root field: the hit types, and the root type of each shared type of
    /// ``rootTypeNames``, with each field of the shared type and, in the row, the two hit fields.
    ///
    /// - Parameter shared: The type definitions of ``GraphQLUnifiedSearch`` (``typeDefinitions()``).
    /// - Returns: The definitions.
    /// - Throws: ``GraphQLCompositionError/invalidComposedSchema(reason:)`` when the SDL of the types does not parse.
    static func rootTypeDefinitions(
        of shared: [any TypeDefinition]
    ) throws(GraphQLCompositionError) -> [any TypeDefinition] {
        let roots = shared.compactMap { type in type as? ObjectTypeDefinition }.compactMap { type -> String? in
            guard let name = rootTypeNames[type.name.value] else {
                return nil
            }
            let hitFields = name == rootRowTypeName ? [UnifiedSearchHits.hitCount, UnifiedSearchHits.hits] : []
            let fields = type.fields.map(rootFieldText(of:)) + hitFields.map(\.definition)
            let description = type.description.map { description in GraphQL.print(ast: description) + " " }
            return (description ?? "") + "type \(name) { \(fields.joined(separator: " ")) }"
        }
        do {
            return try GraphQL.parse(source: ([hitTypeDefinitions()] + roots).joined(separator: "\n")).definitions
                .compactMap { definition in definition as? any TypeDefinition }
        } catch {
            throw .invalidComposedSchema(reason: GraphQLCompositionError.reason(of: error))
        }
    }

    /// Gives the SDL of a field of a shared type in its root type: the same text and name, and the same type with the
    /// root type in the place of each shared type of ``rootTypeNames``.
    ///
    /// - Parameter field: The field of the shared type.
    /// - Returns: The SDL of the field.
    private static func rootFieldText(of field: FieldDefinition) -> String {
        let type = GraphQL.print(ast: field.type)
        let named = UnifiedSearchGroup.namedType(of: type)
        let rootType = rootTypeNames[named].map { root in type.replacingOccurrences(of: named, with: root) }
        let description = field.description.map { description in GraphQL.print(ast: description) + " " }
        return (description ?? "") + field.name.value + ": " + (rootType ?? type)
    }
}

// MARK: - The types in a Graphiti schema

extension SchemaBuilder {
    /// Adds the hit types of the unified search to the schema, with the names and the text of
    /// ``ComposedUnifiedSearch/hitTypeDefinitions()``. The search page of the schema then gives
    /// ``UnifiedSearchHits/pageField``.
    ///
    /// - Returns: This builder, for method chaining.
    @discardableResult
    func addUnifiedSearchHitTypes() -> Self {
        typealias Hits = UnifiedSearchHits
        return add {
            Type(UnifiedSearchHitRange.self, as: Hits.range.name) {
                Field(Hits.rangeStart.name, at: \.start).description(Hits.rangeStart.text)
                Field(Hits.rangeEnd.name, at: \.end).description(Hits.rangeEnd.text)
            }
            .description(Hits.range.text)
            Type(UnifiedSearchHit.self, as: Hits.hit.name) {
                Field(Hits.entryId.name, at: \.entryId).description(Hits.entryId.text)
                Field(Hits.kind.name, at: \.kind).description(Hits.kind.text)
                Field(Hits.author.name, at: \.author).description(Hits.author.text)
                Field(Hits.at.name, at: \.at).description(Hits.at.text)
                Field(Hits.snippet.name, at: \.snippet).description(Hits.snippet.text)
                Field(Hits.ranges.name, at: \.ranges).description(Hits.ranges.text)
                Field(Hits.terms.name, at: \.terms).description(Hits.terms.text)
            }
            .description(Hits.hit.text)
            Type(UnifiedSearchRowHits.self, as: Hits.rowHits.name) {
                Field(Hits.hitCount.name, at: \.hitCount).description(Hits.hitCount.text)
                Field(Hits.hits.name, at: \.hits).description(Hits.hits.text)
            }
            .description(Hits.rowHits.text)
        }
    }
}
