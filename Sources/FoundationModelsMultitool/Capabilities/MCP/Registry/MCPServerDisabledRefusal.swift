// `MCPServerDisabledRefusal` — the refusal of a call of a tool of an MCP
// server that the user turned off (`disable mcp server`) or moved to the Trash
// (`trash mcp server`).
//
// A disable and a trash disconnect the server in each running session
// (`MCPServerConnections.disconnect(_:refusing:)`). Until the next submission boundary
// takes the verbs of the server off the surface, a snippet can still call one
// of them: that call gets this refusal in band, as the two-part answer of
// Extras (`CodedError.toolAnswer`). A call that was in flight at the disable
// ends as `MCPServerError.lost`, with the message of this refusal as the
// reason.
//
// No code of the toolkit fits. `NOT_FOUND` tells that no server has the id,
// and a disabled server stays in the list. Thus the refusal has its own code,
// `MCP_SERVER_DISABLED`.
//
// A trashed server has the code `MCP_SERVER_TRASHED`. Extras and the registry
// have no shared code for an item in the Trash (`Trash` of Extras has only
// `<NOUNS>_UNAVAILABLE`, and `TRASHED_SESSION` is a code of the sessions). The
// record stays in the Trash, so `NOT_FOUND` is not true, and the cure is not
// the cure of a disable: a restore, not an enable. Thus the trash has a code
// of its own, beside `MCP_SERVER_DISABLED`.
//
// An edit of the settings of a server disconnects it in each running session
// of a port that cannot connect with the new settings
// (`MCPServerConnections.edit(_:to:)`). The server stays on, and only a new
// session has it again. That cure is not an enable or a restore, so the edit
// has the code `MCP_SERVER_EDITED`.

import FoundationModelsExtras

/// The refusal of a call of a tool of an MCP server that the user turned off,
/// moved to the Trash, or gave settings that the session cannot use.
public struct MCPServerDisabledRefusal: CodedError, Equatable {
    /// The code of each refusal of a server that the user turned off.
    public static let disabledCode = "MCP_SERVER_DISABLED"

    /// The code of each refusal of a server in the Trash.
    public static let trashedCode = "MCP_SERVER_TRASHED"

    /// The code of each refusal of a server whose new settings a running
    /// session cannot use.
    public static let editedCode = "MCP_SERVER_EDITED"

    /// Why the server is off.
    public enum Cause: Equatable, Sendable {
        /// The user turned the server off (`disable mcp server`).
        case disabled

        /// The user moved the server to the Trash (`trash mcp server`).
        case trashed

        /// The user gave the server new settings (`edit mcp server`), and
        /// the session cannot connect with them.
        case edited
    }

    /// The name of the server.
    public let server: String

    /// Why the server is off.
    public let cause: Cause

    /// Makes the refusal of one server that the user turned off.
    ///
    /// - Parameter server: The name of the server that the user turned off.
    public init(server: String) {
        self.init(server: server, cause: .disabled)
    }

    /// Makes the refusal of one server.
    ///
    /// - Parameters:
    ///   - server: The name of the server.
    ///   - cause: Why the server is off.
    public init(server: String, cause: Cause) {
        self.server = server
        self.cause = cause
    }

    /// ``disabledCode`` for a disable, ``trashedCode`` for a trash, and
    /// ``editedCode`` for an edit.
    public var code: String {
        switch cause {
        case .disabled: Self.disabledCode
        case .trashed: Self.trashedCode
        case .edited: Self.editedCode
        }
    }

    /// The text for a person: the server is off, in the Trash, or has new
    /// settings.
    public var message: String {
        switch cause {
        case .disabled: "The MCP server “\(server)” is turned off."
        case .trashed: "The MCP server “\(server)” is in the Trash."
        case .edited: "The MCP server “\(server)” has new settings. A new session connects it."
        }
    }

    /// The text for the model: the tools of the server do not run, and only
    /// the user turns the server on again or puts it back from the Trash, or
    /// a new session connects it with its new settings.
    public var correction: String? {
        switch cause {
        case .disabled:
            "MCP server \(server) is off, so its tools do not run. Do not call its tools again. To use them, ask the "
                + "user to turn the server on with enable mcp server of the mcpServers tool."
        case .trashed:
            "MCP server \(server) is in the Trash, so its tools do not run. Do not call its tools again. To use them, "
                + "ask the user to put the server back with restore mcp server of the mcpServers tool."
        case .edited:
            "MCP server \(server) has new settings that this session cannot use, so its tools do not run here. Do not "
                + "call its tools again in this session. A new session connects the server with its new settings."
        }
    }
}
