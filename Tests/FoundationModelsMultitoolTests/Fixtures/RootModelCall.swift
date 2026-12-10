import FoundationModelsExtras

/// Runs `body` as the call of the agent of a session: the model of a root session.
///
/// A mutation of a call with no viewer and no `ToolContext` has no known origin, and gives `UNKNOWN_CALLER`. So a
/// test that runs a call of the agent (no viewer) runs it in the `ToolContext` that is bound, or else in the context
/// of one call of a new root session (``LeasedSession``). A call with a viewer is the call of a person, and runs as it
/// is.
///
/// - Parameters:
///   - viewer: The client of the call, or `nil` for the agent.
///   - body: The call.
/// - Returns: What `body` returned.
/// - Throws: What `body` threw.
func asRootModel<Result>(viewer: GraphQLViewer? = nil, _ body: () async throws -> Result) async throws -> Result {
    guard viewer == nil, ToolContext.current == nil else {
        return try await body()
    }
    return try await ToolContext.$current.withValue(LeasedSession().context) { try await body() }
}
