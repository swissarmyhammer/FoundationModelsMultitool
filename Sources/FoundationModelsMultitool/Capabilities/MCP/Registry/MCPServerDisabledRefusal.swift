// `MCPServerDisabledRefusal` — the refusal of a call of a tool of an MCP
// server that the user turned off (`disable mcp server`).
//
// A disable disconnects the server in each running session
// (`MCPServerConnections.disconnect(_:)`). Until the next submission boundary
// takes the verbs of the server off the surface, a snippet can still call one
// of them: that call gets this refusal in band, as the two-part answer of
// Extras (`CodedError.toolAnswer`). A call that was in flight at the disable
// ends as `MCPServerError.lost`, with the message of this refusal as the
// reason.
//
// No code of the toolkit fits. `NOT_FOUND` tells that no server has the id,
// and a disabled server stays in the list. Thus the refusal has its own code,
// `MCP_SERVER_DISABLED`.

import FoundationModelsExtras

/// The refusal of a call of a tool of an MCP server that the user turned off.
public struct MCPServerDisabledRefusal: CodedError, Equatable {
    /// The code of each refusal of this type.
    public static let disabledCode = "MCP_SERVER_DISABLED"

    /// The name of the server.
    public let server: String

    /// Makes the refusal of one server.
    ///
    /// - Parameter server: The name of the server that the user turned off.
    public init(server: String) {
        self.server = server
    }

    /// ``disabledCode``.
    public var code: String {
        Self.disabledCode
    }

    /// The text for a person: the server is off.
    public var message: String {
        "The MCP server “\(server)” is turned off."
    }

    /// The text for the model: the tools of the server do not run, and only
    /// the user turns the server on again.
    public var correction: String? {
        "MCP server \(server) is off, so its tools do not run. Do not call its tools again. To use them, ask the "
            + "user to turn the server on with enable mcp server of the mcpServers tool."
    }
}
