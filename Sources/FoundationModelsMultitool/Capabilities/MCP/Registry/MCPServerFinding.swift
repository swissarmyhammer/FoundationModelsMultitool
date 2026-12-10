// `MCPServerFinding` — the finding of a stored MCP server that breaks a rule
// of the registry, as a catalog diagnostic of the `mcpServers` tool and
// endpoint.

import Foundation
import FoundationModelsExtras

/// The finding of a stored server that breaks a rule of the registry, as a
/// catalog diagnostic.
struct MCPServerFinding {
    /// The code of the finding.
    let code: String

    /// The severity of the finding.
    let severity: CatalogDiagnostic.Severity

    /// The text of the finding.
    let message: String

    /// Makes the finding of an error of the rules.
    ///
    /// - Parameter error: The error of the check.
    init(_ error: any Error) {
        message = "\(error)"
        guard let error = error as? MCPServerRegistryError else {
            code = "INVALID_MCP_SERVER"
            severity = .error
            return
        }
        switch error {
        case .invalidName: (code, severity) = ("INVALID_NAME", .error)
        case .reservedName: (code, severity) = ("RESERVED_NAME", .error)
        case .relativeCommand: (code, severity) = ("RELATIVE_COMMAND", .error)
        case .invalidURL: (code, severity) = ("INVALID_URL", .error)
        case .literalSecret: (code, severity) = ("LITERAL_SECRET", .warning)
        // Each case is named, so a new error of the registry is a compile error here: it needs its own code.
        case .duplicateName, .unknownServer, .secretDeclined, .secretDeclinedAfterWrites, .noSecretStore,
            .conflictingTransport, .noTrash, .notInTrash, .liveNameTaken:
            (code, severity) = ("INVALID_MCP_SERVER", .error)
        }
    }

    /// The diagnostic of a stored entry that does not decode: `DECODE_FAILURE`,
    /// an `ERROR` with no id, because the entry has no name that can be read.
    ///
    /// - Parameter problem: The text of the problem, with its place.
    /// - Returns: The diagnostic.
    static func undecodable(_ problem: String) -> CatalogDiagnostic {
        CatalogDiagnostic(
            code: "DECODE_FAILURE", severity: .error, id: nil, path: nil,
            message: "An MCP server entry of the settings does not decode, so it does not load: \(problem)")
    }

    /// The diagnostic of a stdio server in a host that cannot start a
    /// program: `STDIO_UNAVAILABLE`, an `ERROR`, because the server does not
    /// connect.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The diagnostic.
    static func stdioUnavailable(_ name: String) -> CatalogDiagnostic {
        CatalogDiagnostic(
            code: "STDIO_UNAVAILABLE", severity: .error, id: ToolkitID(name), path: nil,
            message: "MCP server \"\(name)\" runs a program (stdio), which this host cannot start in its mode. Use "
                + "an MCP server with a url, or turn this server off.")
    }

    /// The finding as a diagnostic of one server.
    ///
    /// - Parameter name: The name of the server.
    /// - Returns: The diagnostic, with no path: the servers are a list of the
    ///   settings, not files.
    func diagnostic(of name: String) -> CatalogDiagnostic {
        CatalogDiagnostic(code: code, severity: severity, id: ToolkitID(name), path: nil, message: message)
    }
}
