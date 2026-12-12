// The built static SDL of one catalog group, for the composition of the one schema.

import FoundationModelsExtras
import GraphQL

/// What the parse and the build of one static SDL give: the part of ``GroupPackageSchema`` that only the text of
/// the SDL decides.
///
/// The AST documents and the schema of the GraphQL library are immutable after the build, and the composition only
/// reads them (the resolvers of the composed schema are installed on its own types, never on these), so the copies
/// of the composition can share one built SDL across threads. The schema is the one shared schema of the SDL
/// (`GraphQLSharedSchema`): it is read only, as the composition reads it.
struct BuiltGroupSDL: @unchecked Sendable {
    /// The SDL of the built schema, parsed (``GroupPackageSchema/document``).
    let document: Document

    /// The schema that the SDL builds (``GroupPackageSchema/schema``).
    let schema: GraphQLSchema

    /// Parses and builds an SDL.
    ///
    /// - Parameter sdl: The SDL.
    /// - Returns: The built SDL, or the reason of the refusal of the GraphQL engine.
    static func build(_ sdl: String) -> Result<BuiltGroupSDL, BuildFailure> {
        do {
            let schema = try GraphQLSharedSchema.schema(forSource: sdl)
            return .success(
                BuiltGroupSDL(document: try GraphQL.parse(source: printSchema(schema: schema)), schema: schema))
        } catch {
            return .failure(BuildFailure(reason: GraphQLCompositionError.reason(of: error)))
        }
    }
}

/// The refusal of the GraphQL engine to build an SDL.
struct BuildFailure: Error, Sendable {
    /// The text of the refusal.
    let reason: String
}

/// The built static SDL of the groups, by the text of the SDL.
typealias GroupPackageSchemaCache = OnceCache<String, Result<BuiltGroupSDL, BuildFailure>>
