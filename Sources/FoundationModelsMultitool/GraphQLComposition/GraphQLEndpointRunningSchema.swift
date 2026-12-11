// The schema of an endpoint that a door of this package reads (^9jk4r5j).
//
// The gate of Extras reads the schema that runs the documents of an endpoint
// (`GraphQLEndpoint.executableSchema`), because the SDL does not hold each
// default of a schema that is built in Swift. A door of this package that
// reads a schema (the limits, the check of a secret value, the facts of a
// query) reads the same one, so that no door sees another schema than the
// gate.

import FoundationModelsExtras
import GraphQL

extension GraphQLEndpoint {
    /// The schema that a door reads for this endpoint: the schema that runs its documents, or, for an endpoint that
    /// gives none (an endpoint of a host with only its SDL), the schema that the SDL builds.
    ///
    /// - Returns: The schema.
    /// - Throws: The error of an SDL that does not build.
    func schemaOfDoor() throws -> GraphQLSchema {
        try executableSchema ?? buildSchema(source: schema)
    }
}
