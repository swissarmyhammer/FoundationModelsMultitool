// `GraphQLTypeDefinitionDoorTests` — a document with a definition or an
// extension of the type system is refused at each door (card ^1g46jpr).
//
// GraphQL 4.4.0 gives each operation type of a `schema` definition the kind of
// an operation definition, and a rule of its validation then force-casts it.
// So the validation of the 15 bytes `schema{query:A}` ends the process. The
// parse is safe. Thus the scan of `GraphQLDocumentLimits` refuses each such
// document before any parse, with the code `DOCUMENT_LIMIT`.
//
// A door that does not check does not fail a case: it ends the test process.

import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the refusal of a definition of the type system.
@Suite("GraphQLTypeDefinitionDoorTests", .ownsTemporaryDirectories)
struct GraphQLTypeDefinitionDoorTests {
    /// The document of the crash.
    static let crash = "schema{query:A}"

    /// Documents with a definition or an extension of the type system, at each place where a definition can start.
    static let refused = [
        crash,
        "schema { query: A mutation: B }",
        "{ a } schema{query:A}",
        "query q($v: Int = 1) { a(b: $v) } fragment f on A { b } schema{query:A}",
        "\"d\" schema{query:A}",
        "\"\"\"d\"\"\" schema{query:A}",
        "# { a }\n schema{query:A}",
        "\u{FEFF},\tschema{query:A}",
        "extend schema{query:A}",
        "{ a } extend schema @d",
        "extend type A { a: Int }",
        "type A { a: Int }",
        "scalar A",
        "interface A { a: Int }",
        "union A = B",
        "enum A { B }",
        "input A { a: Int }",
        "directive @a on FIELD",
        "schema @d { query: A }",
        "scalar # { a }\n A",
    ]

    /// Executable documents that use the keywords of the type system as names.
    static let executable = [
        "query type { a }",
        "query schema @extend { a }",
        "{ schema type extend input enum union scalar interface directive }",
        "fragment schema on Query { a } { ...schema }",
        "query q($input: Int) { a(type: $input) }",
        "# schema{query:A}\n{ a }",
        "{ a(b: \"schema{query:A}\") }",
        "{ a(b: { schema: 1 }) { type } }",
    ]

    @Test("a schema document is refused, and the process lives", arguments: GraphQLDocumentLimitDoorTests.Door.allCases)
    func theSchemaDocumentIsRefused(_ door: GraphQLDocumentLimitDoorTests.Door) async throws {
        let answer = try await GraphQLDocumentLimitDoorTests.answer(of: door, to: Self.crash)

        #expect(answer.contains(GraphQLDocumentLimitDoorTests.code), "answer: \(answer.prefix(500))")
    }

    @Test("each definition and extension of the type system is refused", arguments: refused)
    func aTypeSystemDefinitionIsRefused(_ document: String) {
        #expect(GraphQLDocumentLimits.refusal(ofDocument: document)?.code == GraphQLDocumentLimitDoorTests.code)
    }

    @Test("an executable document that uses a keyword as a name is not refused", arguments: executable)
    func anExecutableDocumentPasses(_ document: String) throws {
        #expect(GraphQLDocumentLimits.refusal(ofDocument: document) == nil)
        _ = try GraphQLDocumentLimits.parse(document)
    }

    @Test("the check of a secret value refuses a type definition that names a secret field, with no parse of it")
    func theSecretCheckStillReadsTheText() {
        let refusal = ModelSecretValueCheck.refusal(
            query: "input A { headerSecrets: String = \"x\" }", variables: [:], viewer: nil)

        #expect(refusal != nil)
    }
}
